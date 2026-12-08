import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roventis_retail/app/providers.dart';
import 'package:roventis_retail/app/theme/app_theme.dart';
import 'package:roventis_retail/core/database/app_database.dart';
import 'package:roventis_retail/features/checkout/checkout_service.dart';
import 'package:roventis_retail/features/dashboard/dashboard_page.dart';
import 'package:roventis_retail/features/pos/pos_page.dart';

import 'test_setup.dart';

/// DEFECT-1 regression tests: dashboard metrics must update in the same
/// session after a POS checkout — no restart.
///
/// The bug: [dashboardMetricsProvider] is a cached FutureProvider whose
/// only watched dependency is the (unchanging) database instance, and
/// nothing invalidated it after checkout, so the dashboard kept showing
/// pre-sale values until the app restarted.
///
/// These tests reproduce the bug's exact conditions: ONE long-lived
/// [ProviderContainer] is shared (via [UncontrolledProviderScope])
/// across dashboard and POS pumps, so the provider is computed once and
/// cached. Without the invalidation in `PosPage._openPayment`, the
/// dashboard still shows ₹0.00 after a sale; with it, the re-pumped
/// dashboard re-queries the persisted records and shows the sale.
///
/// Demo prices (tax-inclusive): Tata Salt 1 kg ₹28.00 incl. 5% GST
/// (1 unit: taxable 2667, tax 133, CGST 67, SGST 66); Tata Gold Tea
/// 250 g ₹155.00 incl. 5% (taxable 14762, tax 738, CGST 369, SGST 369).
void main() {
  ensureSqlite3ForTests();

  Future<AppDatabase> seededDb() async {
    final db = AppDatabase.memory();
    await db.seedIfEmpty();
    return db;
  }

  ProviderContainer sharedContainer(AppDatabase db) {
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);
    return container;
  }

  /// Pump [page] inside the SAME container every time, so cached
  /// providers survive the page switch — exactly like navigating in
  /// the real app.
  Future<void> pumpInContainer(
    WidgetTester tester,
    ProviderContainer container,
    Widget page,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: AppTheme.light, home: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> addProduct(WidgetTester tester, String name) async {
    await tester.tap(find.text(name));
    await tester.pumpAndSettle();
  }

  Future<void> openPayment(WidgetTester tester) async {
    await tester.tap(find.text('Charge  •  F4'));
    await tester.pumpAndSettle();
    expect(find.text('Payment'), findsOneWidget);
    expect(find.text('Amount due'), findsOneWidget);
  }

  /// Complete the open payment dialog (cash defaults to the amount due)
  /// and return to the POS page via "New sale".
  Future<void> completeSaleAndNewSale(WidgetTester tester) async {
    await tester.tap(find.text('Complete sale'));
    await tester.pumpAndSettle();
    expect(find.text('Sale completed'), findsWidgets);
    expect(find.textContaining('RVT/'), findsOneWidget);
    await tester.tap(find.text('New sale'));
    await tester.pumpAndSettle();
    expect(find.text('Cart is empty'), findsOneWidget);
  }

  Future<CompletedSale> sellViaService({
    required CheckoutService checkout,
    required String key,
    required Product product,
    int quantity = 1,
    required List<PaymentInput> payments,
  }) => checkout.completeCheckout(
    CheckoutRequest(
      idempotencyKey: key,
      lines: [CheckoutLineInput(productId: product.id, quantity: quantity)],
      payments: payments,
    ),
  );

  group('DEFECT-1: dashboard refreshes after checkout (same session)', () {
    testWidgets('Test A — cash checkout updates dashboard live', (
      tester,
    ) async {
      final db = await seededDb();
      addTearDown(db.close);
      final container = sharedContainer(db);

      // Open dashboard: no sales yet.
      await pumpInContainer(tester, container, const DashboardPage());
      expect(find.text("TODAY'S SALES"), findsOneWidget);
      expect(find.text('₹0.00'), findsWidgets);
      expect(find.text('No sales recorded today'), findsOneWidget);

      // Complete a ₹28.00 cash sale through the real POS UI.
      await pumpInContainer(tester, container, const PosPage());
      await addProduct(tester, 'Tata Salt 1 kg');
      await openPayment(tester);
      await completeSaleAndNewSale(tester);

      // Back to the dashboard WITHOUT restarting: the sale must show.
      await pumpInContainer(tester, container, const DashboardPage());
      expect(find.text('₹28.00'), findsWidgets);
      expect(find.text('1 items sold'), findsOneWidget);
      expect(find.text('RVT/2026-27/000001'), findsOneWidget);
      expect(find.text('Cash recorded'), findsOneWidget);
      expect(find.text('GST collected'), findsOneWidget);
      expect(find.text('No sales recorded today'), findsNothing);
    });

    testWidgets('Test B — split cash + UPI checkout updates dashboard', (
      tester,
    ) async {
      final db = await seededDb();
      addTearDown(db.close);
      final container = sharedContainer(db);

      await pumpInContainer(tester, container, const DashboardPage());
      expect(find.text('₹0.00'), findsWidgets);

      await pumpInContainer(tester, container, const PosPage());
      await addProduct(tester, 'Tata Gold Tea 250 g');
      await openPayment(tester);

      await tester.tap(find.text('Add UPI'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('tender-amount-cash')),
        '100',
      );
      await tester.enterText(find.byKey(const Key('tender-amount-upi')), '55');
      await tester.enterText(
        find.byKey(const Key('tender-reference-upi')),
        'UPI123',
      );
      await tester.pumpAndSettle();
      await completeSaleAndNewSale(tester);

      await pumpInContainer(tester, container, const DashboardPage());
      expect(find.text('₹155.00'), findsWidgets);
      expect(find.text('1 items sold'), findsOneWidget);
      expect(find.text('RVT/2026-27/000001'), findsOneWidget);
      // The split is visible in the breakdown: cash ₹100, UPI ₹55.
      expect(find.text('Cash recorded'), findsOneWidget);
      expect(find.text('₹100.00'), findsOneWidget);
      expect(find.text('UPI recorded'), findsOneWidget);
      expect(find.text('₹55.00'), findsOneWidget);
    });

    test('Test C — stock metrics update after a sale', () async {
      final db = await seededDb();
      addTearDown(db.close);
      final container = sharedContainer(db);
      final checkout = CheckoutService(db);
      final salt = (await db.getActiveProducts()).firstWhere(
        (p) => p.name == 'Tata Salt 1 kg',
      );

      final before = await container.read(dashboardMetricsProvider.future);
      expect(before.transactionsToday, 0);
      expect(before.itemsSoldToday, 0);
      expect(before.inventoryValue.paise, 8564200);

      await sellViaService(
        checkout: checkout,
        key: 'stock-1',
        product: salt,
        payments: const [
          PaymentInput(method: PaymentMethod.cash, amountPaise: 2800),
        ],
      );
      // This is what PosPage._openPayment does on success.
      container.invalidate(dashboardMetricsProvider);
      container.invalidate(salesHistoryProvider);

      final after = await container.read(dashboardMetricsProvider.future);
      expect(after.transactionsToday, 1);
      expect(after.itemsSoldToday, 1);
      expect(after.todaySales.paise, 2800);
      // Inventory value drops by exactly one unit's purchase cost.
      expect(
        after.inventoryValue.paise,
        before.inventoryValue.paise - salt.purchaseCostPaise,
      );
      expect(after.recentSales.length, 1);
      // The ledger confirms the deduction: 120 -> 119 units.
      expect(await db.stockBalanceMilli(salt.id), 119000);
    });

    testWidgets('Test D — failed checkout leaves dashboard unchanged', (
      tester,
    ) async {
      final db = await seededDb();
      addTearDown(db.close);
      final container = sharedContainer(db);

      await pumpInContainer(tester, container, const DashboardPage());
      expect(find.text('₹0.00'), findsWidgets);

      await pumpInContainer(tester, container, const PosPage());
      await addProduct(tester, 'Tata Salt 1 kg');
      await openPayment(tester);

      // ₹10 tendered for a ₹28.00 bill: the dialog must refuse it.
      await tester.enterText(find.byKey(const Key('tender-amount-cash')), '10');
      await tester.pumpAndSettle();
      expect(find.text('Received is short by ₹18.00.'), findsOneWidget);
      await tester.tap(find.text('Complete sale'));
      await tester.pumpAndSettle();
      // Still on the dialog — no sale was recorded.
      expect(find.text('Payment'), findsOneWidget);
      expect((await db.recentSales(limit: 5)).items, isEmpty);

      // Dashboard still shows the honest pre-sale state: no fictitious sale.
      await pumpInContainer(tester, container, const DashboardPage());
      expect(find.text('₹0.00'), findsWidgets);
      expect(find.text('No sales recorded today'), findsOneWidget);
      expect(find.text('RVT/2026-27/000001'), findsNothing);
    });

    test('Test E — idempotent repeat does not double-count metrics', () async {
      final db = await seededDb();
      addTearDown(db.close);
      final container = sharedContainer(db);
      final checkout = CheckoutService(db);
      final salt = (await db.getActiveProducts()).firstWhere(
        (p) => p.name == 'Tata Salt 1 kg',
      );
      const payments = [
        PaymentInput(method: PaymentMethod.cash, amountPaise: 2800),
      ];

      Future<DashboardMetrics> refreshedMetrics() async {
        container.invalidate(dashboardMetricsProvider);
        container.invalidate(salesHistoryProvider);
        return container.read(dashboardMetricsProvider.future);
      }

      await sellViaService(
        checkout: checkout,
        key: 'idem-1',
        product: salt,
        payments: payments,
      );
      final first = await refreshedMetrics();
      expect(first.todaySales.paise, 2800);
      expect(first.transactionsToday, 1);
      expect(first.itemsSoldToday, 1);

      // The same idempotency key again: the service returns the
      // ORIGINAL sale; the dashboard must not count it twice.
      final repeated = await sellViaService(
        checkout: checkout,
        key: 'idem-1',
        product: salt,
        payments: payments,
      );
      expect(repeated.sale.id, first.recentSales.first.id);
      final second = await refreshedMetrics();
      expect(second.todaySales.paise, 2800);
      expect(second.transactionsToday, 1);
      expect(second.itemsSoldToday, 1);
      expect((await db.recentSales()).total, 1);

      // History agrees: one sale, not two.
      final history = await container.read(
        salesHistoryProvider(const SalesHistoryFilter()).future,
      );
      expect(history.total, 1);
    });

    testWidgets('Test F — multiple sales keep updating the dashboard', (
      tester,
    ) async {
      final db = await seededDb();
      addTearDown(db.close);
      final container = sharedContainer(db);

      await pumpInContainer(tester, container, const DashboardPage());
      expect(find.text('₹0.00'), findsWidgets);

      // Sale 1: Tata Salt ₹28.00 cash.
      await pumpInContainer(tester, container, const PosPage());
      await addProduct(tester, 'Tata Salt 1 kg');
      await openPayment(tester);
      await completeSaleAndNewSale(tester);

      await pumpInContainer(tester, container, const DashboardPage());
      expect(find.text('₹28.00'), findsWidgets);
      expect(find.text('1 items sold'), findsOneWidget);
      expect(find.text('RVT/2026-27/000001'), findsOneWidget);

      // Sale 2: Tata Gold Tea ₹155.00 cash — metrics must move again.
      await pumpInContainer(tester, container, const PosPage());
      await addProduct(tester, 'Tata Gold Tea 250 g');
      await openPayment(tester);
      await completeSaleAndNewSale(tester);

      await pumpInContainer(tester, container, const DashboardPage());
      expect(find.text('₹183.00'), findsWidgets);
      expect(find.text('2 items sold'), findsOneWidget);
      expect(find.text('2 bills'), findsOneWidget);
      expect(find.text('RVT/2026-27/000001'), findsOneWidget);
      expect(find.text('RVT/2026-27/000002'), findsOneWidget);
    });
  });
}
