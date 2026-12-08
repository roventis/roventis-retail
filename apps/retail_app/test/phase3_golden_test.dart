// Goldens are rendered on Linux; Windows font rendering differs, so the
// pixel comparison fails even though the screens are correct. Linux CI
// covers all goldens. This file contains only golden tests, so the whole
// file is skipped on Windows.
@OnPlatform({
  'windows': Skip(
    'Goldens are rendered on Linux; Windows font rendering differs — Linux CI covers all goldens.',
  ),
})
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roventis_retail/app/providers.dart';
import 'package:roventis_retail/app/theme/app_theme.dart';
import 'package:roventis_retail/core/database/app_database.dart';
import 'package:roventis_retail/core/money/money.dart';
import 'package:roventis_retail/features/checkout/checkout_service.dart';
import 'package:roventis_retail/features/checkout/receipt.dart';
import 'package:roventis_retail/features/dashboard/dashboard_page.dart';
import 'package:roventis_retail/features/pos/payment_dialog.dart';
import 'package:roventis_retail/features/pos/pos_page.dart';
import 'package:roventis_retail/features/pos/receipt_preview_page.dart';
import 'package:roventis_retail/features/pos/sale_completion_page.dart';
import 'package:roventis_retail/features/sales/sales_history_page.dart';

import 'test_setup.dart';

/// Visual verification for the Phase 3 checkout screens. Same pattern as
/// the Phase 1/2 goldens: real Inter font + MaterialIcons, real seeded
/// database, real checkouts through [CheckoutService]. Regenerate with
/// `flutter test --update-goldens test/phase3_golden_test.dart`.
///
/// Determinism: every sale in these goldens is created with a FIXED
/// timestamp (2026-12-08 10:30 UTC), so invoice numbers, dates and
/// totals never change between runs. The dashboard-with-sales golden
/// overrides [dashboardMetricsProvider] with metrics built from that
/// same fixed-day sale via the real [AppDatabase.dailySalesSummary] —
/// the provider's "today" window depends on the clock, so it cannot
/// produce a stable golden from a fixed-date sale on its own; the
/// metrics computation itself is covered by
/// test/sales_dashboard_test.dart. Rendered dates use the ambient local
/// timezone (America/Los_Angeles on this host), like any on-screen date.
/// The goldens were rendered in that timezone, so run with
/// TZ=America/Los_Angeles — CI pins it — when the host timezone differs,
/// or the four sale-time goldens will mismatch by the offset.
void main() {
  ensureSqlite3ForTests();

  setUpAll(() async {
    final inter = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/fonts/Inter-Variable.ttf'));
    await inter.load();
    try {
      final exeDir = File(Platform.resolvedExecutable).parent;
      final candidates = [
        '${exeDir.path}/../../material_fonts/MaterialIcons-Regular.otf',
        '${exeDir.path}/../../artifacts/material_fonts/MaterialIcons-Regular.otf',
      ];
      for (final path in candidates) {
        final icons = File(path);
        if (await icons.exists()) {
          final loader = FontLoader('MaterialIcons')
            ..addFont(icons.readAsBytes().then((b) => ByteData.view(b.buffer)));
          await loader.load();
          break;
        }
      }
    } catch (_) {
      // Icons stay as placeholders in the goldens only.
    }
  });

  /// Fixed sale timestamp: deterministic invoice dates in every golden.
  final fixedAt = DateTime.utc(2026, 12, 8, 10, 30);

  Future<AppDatabase> seededDb() async {
    final db = AppDatabase.memory();
    await db.seedIfEmpty();
    return db;
  }

  Future<void> setSurface(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Widget wrap(
    AppDatabase db,
    Widget child, {
    List<Override> extraOverrides = const [],
  }) {
    return ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db), ...extraOverrides],
      child: MaterialApp(theme: AppTheme.light, home: child),
    );
  }

  Future<CompletedSale> sellSaltCash(AppDatabase db, Product salt) =>
      CheckoutService(db).completeCheckout(
        CheckoutRequest(
          idempotencyKey: 'golden-salt-1',
          lines: [CheckoutLineInput(productId: salt.id, quantity: 1)],
          payments: const [
            PaymentInput(method: PaymentMethod.cash, amountPaise: 2800),
          ],
          at: fixedAt,
        ),
      );

  Future<void> pumpPosWithCart(WidgetTester tester, AppDatabase db) async {
    await setSurface(tester, const Size(1280, 800));
    await tester.pumpWidget(wrap(db, const PosPage()));
    await tester.pumpAndSettle();
    // Tap the product GRID tile: once a product is in the cart its name
    // also appears in the cart pane, so scope to the first match.
    await tester.tap(find.text('Tata Salt 1 kg').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tata Salt 1 kg').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tata Gold Tea 250 g').first);
    await tester.pumpAndSettle();
  }

  /// Dashboard metrics for the fixed sale day, built from the real
  /// database aggregates — the same figures the live provider returns
  /// for that day, with the clock-dependent "today" window pinned.
  Future<DashboardMetrics> fixedDayMetrics(AppDatabase db) async {
    final products = await db.getActiveProducts();
    final categories = await db.getActiveCategories();
    final stock = await db.stockByProduct();
    final demo = await db.getSetting('demo_mode') == '1';
    final day = localDayRangeUtc(DateTime(2026, 12, 8, 10, 30));
    final summary = await db.dailySalesSummary(day.startUtc, day.endUtc);
    final recent = await db.recentSales(limit: 10);
    final recentMethods = await db.paymentMethodsBySale(
      recent.items.map((s) => s.id),
    );

    var inventoryPaise = 0;
    var lowStock = 0;
    final lowNames = <String>[];
    final byCategory = <String, int>{};
    final catName = {for (final c in categories) c.id: c.name};
    for (final product in products) {
      final qtyUnits = (stock[product.id] ?? 0) ~/ 1000;
      inventoryPaise += qtyUnits * product.purchaseCostPaise;
      if (qtyUnits <= product.reorderLevel) {
        lowStock++;
        lowNames.add(product.name);
      }
      final cat = catName[product.categoryId] ?? 'Uncategorised';
      byCategory[cat] =
          (byCategory[cat] ?? 0) + qtyUnits * product.purchaseCostPaise;
    }

    return DashboardMetrics(
      todaySales: Money(summary.grandTotalPaise),
      transactionsToday: summary.saleCount,
      itemsSoldToday: summary.itemsSoldMilli ~/ 1000,
      totalDiscountsToday: Money(
        summary.itemDiscountPaise + summary.billDiscountPaise,
      ),
      totalGstToday: Money(summary.totalTaxPaise),
      cashToday: Money(summary.cashPaise),
      upiToday: Money(summary.upiPaise),
      cardToday: Money(summary.cardPaise),
      inventoryValue: Money(inventoryPaise),
      productCount: products.length,
      lowStockCount: lowStock,
      lowStockNames: lowNames,
      inventoryValueByCategory: {
        for (final e in byCategory.entries) e.key: Money(e.value),
      },
      recentSales: recent.items,
      recentPaymentMethods: recentMethods,
      isDemo: demo,
    );
  }

  group('Phase 3 goldens', () {
    testWidgets('POS checkout screen — desktop 1280x800', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await setSurface(tester, const Size(1280, 800));
      await tester.pumpWidget(wrap(db, const PosPage()));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(PosPage),
        matchesGoldenFile('goldens/phase_3/pos_checkout_desktop.png'),
      );
    });

    testWidgets('POS cart with products — desktop 1280x800', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpPosWithCart(tester, db);
      await expectLater(
        find.byType(PosPage),
        matchesGoldenFile('goldens/phase_3/pos_cart_with_products.png'),
      );
    });

    testWidgets('payment dialog — desktop 1280x800', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await setSurface(tester, const Size(1280, 800));
      await tester.pumpWidget(wrap(db, const PosPage()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tata Salt 1 kg'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Charge  •  F4'));
      await tester.pumpAndSettle();
      expect(find.byType(PaymentDialog), findsOneWidget);
      await expectLater(
        find.byType(PaymentDialog),
        matchesGoldenFile('goldens/phase_3/payment_dialog_desktop.png'),
      );
    });

    testWidgets('sale completion screen — desktop 1280x800', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      final salt = (await db.getActiveProducts()).firstWhere(
        (p) => p.name == 'Tata Salt 1 kg',
      );
      final completed = await sellSaltCash(db, salt);
      final store = await db.getStore();
      await setSurface(tester, const Size(1280, 800));
      await tester.pumpWidget(
        wrap(db, SaleCompletionPage(completed: completed, store: store)),
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(SaleCompletionPage),
        matchesGoldenFile('goldens/phase_3/sale_completion_desktop.png'),
      );
    });

    testWidgets('receipt preview — desktop 1280x800', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      final salt = (await db.getActiveProducts()).firstWhere(
        (p) => p.name == 'Tata Salt 1 kg',
      );
      final completed = await sellSaltCash(db, salt);
      final store = await db.getStore();
      final receipt = ReceiptModel.fromCompletedSale(
        completed: completed,
        store: store,
      );
      await setSurface(tester, const Size(1280, 800));
      await tester.pumpWidget(wrap(db, ReceiptPreviewPage(receipt: receipt)));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(ReceiptPreviewPage),
        matchesGoldenFile('goldens/phase_3/receipt_preview_desktop.png'),
      );
    });

    testWidgets('sales history — desktop 1280x800', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      final products = await db.getActiveProducts();
      final salt = products.firstWhere((p) => p.name == 'Tata Salt 1 kg');
      final tea = products.firstWhere((p) => p.name == 'Tata Gold Tea 250 g');
      final checkout = CheckoutService(db);
      await checkout.completeCheckout(
        CheckoutRequest(
          idempotencyKey: 'golden-hist-1',
          lines: [CheckoutLineInput(productId: salt.id, quantity: 2)],
          payments: const [
            PaymentInput(method: PaymentMethod.cash, amountPaise: 5600),
          ],
          at: fixedAt,
        ),
      );
      await checkout.completeCheckout(
        CheckoutRequest(
          idempotencyKey: 'golden-hist-2',
          lines: [CheckoutLineInput(productId: tea.id, quantity: 1)],
          payments: const [
            PaymentInput(method: PaymentMethod.upi, amountPaise: 15500),
          ],
          at: fixedAt.add(const Duration(hours: 1)),
        ),
      );
      await setSurface(tester, const Size(1280, 800));
      await tester.pumpWidget(wrap(db, const SalesHistoryPage()));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(SalesHistoryPage),
        matchesGoldenFile('goldens/phase_3/sales_history_desktop.png'),
      );
    });

    testWidgets('dashboard with sales — desktop 1280x800', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      final salt = (await db.getActiveProducts()).firstWhere(
        (p) => p.name == 'Tata Salt 1 kg',
      );
      await sellSaltCash(db, salt);
      final metrics = await fixedDayMetrics(db);
      await setSurface(tester, const Size(1280, 800));
      await tester.pumpWidget(
        wrap(
          db,
          const DashboardPage(),
          extraOverrides: [
            dashboardMetricsProvider.overrideWith((ref) async => metrics),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(DashboardPage),
        matchesGoldenFile('goldens/phase_3/dashboard_with_sales.png'),
      );
    });

    testWidgets('dashboard empty state — desktop 1280x800', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await setSurface(tester, const Size(1280, 800));
      await tester.pumpWidget(wrap(db, const DashboardPage()));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(DashboardPage),
        matchesGoldenFile('goldens/phase_3/dashboard_empty.png'),
      );
    });
  });
}
