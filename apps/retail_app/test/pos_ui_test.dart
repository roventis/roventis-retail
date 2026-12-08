import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roventis_retail/app/providers.dart';
import 'package:roventis_retail/app/theme/app_theme.dart';
import 'package:roventis_retail/core/database/app_database.dart';
import 'package:roventis_retail/features/pos/money_input.dart';
import 'package:roventis_retail/features/pos/pos_page.dart';

import 'test_setup.dart';

/// Widget tests for the Phase 3 POS UI, against a seeded in-memory
/// database. No real database is touched.
/// Demo products are tax-INCLUSIVE: Tata Salt 1 kg sells at ₹28.00
/// incl. 5% GST (120 units in stock), Tata Gold Tea 250 g at ₹155.00
/// incl. 5% GST.
void main() {
  ensureSqlite3ForTests();

  Future<AppDatabase> seededDb() async {
    final db = AppDatabase.memory();
    await db.seedIfEmpty();
    return db;
  }

  Future<void> pumpPos(WidgetTester tester, AppDatabase db) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(theme: AppTheme.light, home: const PosPage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// The search box is the first TextField in the widget tree (product
  /// pane renders before the cart pane).
  Finder searchField() => find.byType(TextField).first;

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

  group('Phase 3 POS widgets', () {
    testWidgets('POS loads with products and an empty cart', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpPos(tester, db);

      expect(find.text('Point of Sale'), findsOneWidget);
      expect(find.text('CHECKOUT LIVE'), findsOneWidget);
      expect(find.text('Tata Salt 1 kg'), findsOneWidget);
      expect(find.text('Tata Gold Tea 250 g'), findsOneWidget);
      expect(find.text('Cart is empty'), findsOneWidget);
      expect(find.text('Current bill'), findsOneWidget);
    });

    testWidgets('search filters the product grid', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpPos(tester, db);

      await tester.enterText(searchField(), 'Salt');
      await tester.pumpAndSettle();

      expect(find.text('Tata Salt 1 kg'), findsOneWidget);
      expect(find.text('Tata Gold Tea 250 g'), findsNothing);
    });

    testWidgets('tapping a product adds it and shows the GST breakdown', (
      tester,
    ) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpPos(tester, db);

      await addProduct(tester, 'Tata Salt 1 kg');

      // ₹28.00 incl. 5%: taxable ₹26.67, tax ₹1.33 -> CGST ₹0.67, SGST ₹0.66.
      expect(find.text('Taxable value'), findsOneWidget);
      expect(find.text('CGST'), findsOneWidget);
      expect(find.text('SGST'), findsOneWidget);
      expect(find.text('IGST'), findsNothing);
      expect(find.text('Total GST'), findsOneWidget);
      expect(find.text('TOTAL'), findsOneWidget);
      expect(find.text('₹28.00'), findsWidgets);
    });

    testWidgets('quantity buttons and remove work', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpPos(tester, db);

      await addProduct(tester, 'Tata Salt 1 kg');
      await tester.tap(find.byTooltip('Increase quantity'));
      await tester.pumpAndSettle();
      expect(find.text('₹56.00'), findsWidgets);

      await tester.tap(find.byTooltip('Decrease quantity'));
      await tester.pumpAndSettle();
      expect(find.text('₹28.00'), findsWidgets);

      await tester.tap(find.byTooltip('Remove item'));
      await tester.pumpAndSettle();
      expect(find.text('Cart is empty'), findsOneWidget);
    });

    testWidgets('payment dialog rejects insufficient cash', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpPos(tester, db);

      await addProduct(tester, 'Tata Salt 1 kg');
      await openPayment(tester);

      await tester.enterText(find.byKey(const Key('tender-amount-cash')), '10');
      await tester.pumpAndSettle();
      expect(find.text('Received is short by ₹18.00.'), findsOneWidget);

      await tester.tap(find.text('Complete sale'));
      await tester.pumpAndSettle();
      // Still on the dialog, no sale recorded.
      expect(find.text('Payment'), findsOneWidget);
      expect(find.text('Received is short by ₹18.00.'), findsOneWidget);
      expect((await db.recentSales(limit: 5)).items, isEmpty);
    });

    testWidgets('successful cash sale shows completion and persists', (
      tester,
    ) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpPos(tester, db);
      final salt = (await db.getActiveProducts()).firstWhere(
        (p) => p.name == 'Tata Salt 1 kg',
      );

      await addProduct(tester, 'Tata Salt 1 kg');
      await openPayment(tester);

      await tester.tap(find.text('Complete sale'));
      await tester.pumpAndSettle();

      expect(find.text('Sale completed'), findsWidgets);
      expect(find.textContaining('RVT/'), findsOneWidget);
      expect(find.text('₹28.00'), findsWidgets);

      // Persisted: one sale, one stock movement, salt stock 120 -> 119.
      final recent = await db.recentSales(limit: 1);
      expect(recent.items.length, 1);
      expect(recent.items.first.grandTotalPaise, 2800);
      final stock = await db.stockByProduct();
      expect(stock[salt.id], 119000);

      // Receipt preview from the persisted sale.
      await tester.tap(find.text('View invoice'));
      await tester.pumpAndSettle();
      expect(find.text('TAX INVOICE'), findsOneWidget);
      expect(find.textContaining('RVT/'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.text('New sale'));
      await tester.pumpAndSettle();
      expect(find.text('Cart is empty'), findsOneWidget);
    });

    testWidgets('split payment cash + UPI completes the sale', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpPos(tester, db);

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

      await tester.tap(find.text('Complete sale'));
      await tester.pumpAndSettle();

      expect(find.text('Sale completed'), findsWidgets);
      final recent = await db.recentSales(limit: 1);
      expect(recent.items.length, 1);
      expect(recent.items.first.grandTotalPaise, 15500);
      final payments = await db.paymentsForSale(recent.items.first.id);
      expect(payments.length, 2);
      expect(payments.map((p) => (p.method, p.amountPaise)).toSet(), {
        ('cash', 10000),
        ('upi', 5500),
      });
      expect(payments.firstWhere((p) => p.method == 'upi').reference, 'UPI123');
    });

    testWidgets('inter-state sale needs a customer state code', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpPos(tester, db);

      await addProduct(tester, 'Tata Salt 1 kg');
      await tester.tap(find.text('Inter-state'));
      await tester.pumpAndSettle();
      // IGST replaces the CGST/SGST split.
      expect(find.text('IGST'), findsOneWidget);
      expect(find.text('CGST'), findsNothing);

      await tester.tap(find.text('Charge  •  F4'));
      await tester.pump();
      expect(
        find.text(
          'An inter-state (IGST) sale needs the customer state code '
          '(2 digits, e.g. 29 for Karnataka).',
        ),
        findsOneWidget,
      );
      expect(find.text('Payment'), findsNothing);

      await tester.enterText(
        find.byKey(const Key('customer-state-code')),
        '29',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Charge  •  F4'));
      await tester.pumpAndSettle();
      expect(find.text('Payment'), findsOneWidget);
    });
  });

  group('money input parsing (integer paise only)', () {
    test('parseRupeesToPaise', () {
      expect(parseRupeesToPaise('28'), 2800);
      expect(parseRupeesToPaise('28.50'), 2850);
      expect(parseRupeesToPaise('28.5'), 2850);
      expect(parseRupeesToPaise('0.01'), 1);
      expect(parseRupeesToPaise(''), isNull);
      expect(parseRupeesToPaise('  '), isNull);
      expect(parseRupeesToPaise('-5'), isNull);
      expect(parseRupeesToPaise('1.234'), isNull);
      expect(parseRupeesToPaise('abc'), isNull);
      expect(parseRupeesToPaise('28.'), isNull);
    });

    test('parsePercentToBps', () {
      expect(parsePercentToBps('10'), 1000);
      expect(parsePercentToBps('12.5'), 1250);
      expect(parsePercentToBps('12.25'), 1225);
      expect(parsePercentToBps(''), isNull);
      expect(parsePercentToBps('-1'), isNull);
      expect(parsePercentToBps('1.234'), isNull);
    });

    test('formatPaiseAsRupeesInput', () {
      expect(formatPaiseAsRupeesInput(2800), '28');
      expect(formatPaiseAsRupeesInput(2850), '28.50');
      expect(formatPaiseAsRupeesInput(5), '0.05');
    });
  });
}
