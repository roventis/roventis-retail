import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roventis_retail/app/providers.dart';
import 'package:roventis_retail/app/theme/app_theme.dart';
import 'package:roventis_retail/core/checkout/discount_calculation.dart';
import 'package:roventis_retail/core/database/app_database.dart';
import 'package:roventis_retail/features/checkout/checkout_service.dart';
import 'package:roventis_retail/features/dashboard/dashboard_page.dart';
import 'package:roventis_retail/features/sales/sale_detail_page.dart';
import 'package:roventis_retail/features/sales/sales_history_page.dart';

import 'test_setup.dart';

/// Stage 5 tests: daily sales summary + dashboard + sales history, all
/// against a seeded in-memory database with real checkouts.
///
/// Demo prices (tax-inclusive): Tata Salt 1 kg ₹28.00 incl. 5% GST
/// (1 unit: taxable 2667, tax 133, CGST 67, SGST 66); Tata Gold Tea
/// 250 g ₹155.00 incl. 5% (taxable 14762, tax 738, CGST 369, SGST 369).
/// Day boundaries are computed from LOCAL midnight, converted to UTC —
/// the same conversion the dashboard provider performs — so these tests
/// hold in any timezone.
void main() {
  setUpAll(ensureSqlite3ForTests);

  late AppDatabase db;
  late CheckoutService checkout;
  late Product salt;
  late Product tea;

  /// Local midnight today, as a UTC instant.
  DateTime dayStartUtc() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day).toUtc();
  }

  DateTime dayEndUtc() => dayStartUtc().add(const Duration(days: 1));

  setUp(() async {
    db = AppDatabase.memory();
    await db.seedIfEmpty();
    checkout = CheckoutService(db);
    final products = await db.getActiveProducts();
    salt = products.firstWhere((p) => p.name == 'Tata Salt 1 kg');
    tea = products.firstWhere((p) => p.name == 'Tata Gold Tea 250 g');
  });

  tearDown(() async {
    await db.close();
  });

  Future<CompletedSale> sell({
    required String key,
    required Product product,
    int quantity = 1,
    required List<PaymentInput> payments,
    DateTime? at,
    Discount itemDiscount = const Discount.none(),
    Discount billDiscount = const Discount.none(),
    String? customerName,
  }) => checkout.completeCheckout(
    CheckoutRequest(
      idempotencyKey: key,
      lines: [
        CheckoutLineInput(
          productId: product.id,
          quantity: quantity,
          itemDiscount: itemDiscount,
        ),
      ],
      billDiscount: billDiscount,
      customerName: customerName,
      payments: payments,
      at: at,
    ),
  );

  Future<DashboardMetrics> dashboardMetrics() async {
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);
    return container.read(dashboardMetricsProvider.future);
  }

  Future<void> pumpPage(
    WidgetTester tester,
    Widget page, {
    Size size = const Size(1280, 800),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(theme: AppTheme.light, home: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('daily sales summary (database)', () {
    test('no sales today: summary is all zeros', () async {
      final summary = await db.dailySalesSummary(dayStartUtc(), dayEndUtc());
      expect(summary.saleCount, 0);
      expect(summary.grandTotalPaise, 0);
      expect(summary.itemDiscountPaise, 0);
      expect(summary.billDiscountPaise, 0);
      expect(summary.totalTaxPaise, 0);
      expect(summary.cashPaise, 0);
      expect(summary.upiPaise, 0);
      expect(summary.cardPaise, 0);
      expect(summary.itemsSoldMilli, 0);

      final metrics = await dashboardMetrics();
      expect(metrics.todaySales.paise, 0);
      expect(metrics.transactionsToday, 0);
      expect(metrics.itemsSoldToday, 0);
      expect(metrics.totalDiscountsToday.paise, 0);
      expect(metrics.totalGstToday.paise, 0);
      expect(metrics.recentSales, isEmpty);
    });

    test('one cash sale today appears in the summary', () async {
      await sell(
        key: 's1',
        product: salt,
        payments: const [
          PaymentInput(method: PaymentMethod.cash, amountPaise: 2800),
        ],
        at: dayStartUtc().add(const Duration(hours: 2)),
      );

      final summary = await db.dailySalesSummary(dayStartUtc(), dayEndUtc());
      expect(summary.saleCount, 1);
      expect(summary.grandTotalPaise, 2800);
      expect(summary.totalTaxPaise, 133);
      expect(summary.cashPaise, 2800);
      expect(summary.upiPaise, 0);
      expect(summary.cardPaise, 0);
      expect(summary.itemsSoldMilli, 1000);

      final metrics = await dashboardMetrics();
      expect(metrics.todaySales.paise, 2800);
      expect(metrics.transactionsToday, 1);
      expect(metrics.itemsSoldToday, 1);
      expect(metrics.totalGstToday.paise, 133);
      expect(metrics.cashToday.paise, 2800);
      expect(metrics.recentSales.length, 1);
      expect(metrics.recentSales.first.invoiceNumber, 'RVT/2026-27/000001');
    });

    test('multiple sales and split payments aggregate by method', () async {
      final start = dayStartUtc();
      await sell(
        key: 'm1',
        product: salt,
        payments: const [
          PaymentInput(method: PaymentMethod.cash, amountPaise: 2800),
        ],
        at: start.add(const Duration(hours: 1)),
      );
      await sell(
        key: 'm2',
        product: tea,
        payments: const [
          PaymentInput(method: PaymentMethod.upi, amountPaise: 15500),
        ],
        at: start.add(const Duration(hours: 2)),
      );
      await sell(
        key: 'm3',
        product: tea,
        payments: const [
          PaymentInput(method: PaymentMethod.cash, amountPaise: 10000),
          PaymentInput(method: PaymentMethod.upi, amountPaise: 4000),
          PaymentInput(method: PaymentMethod.card, amountPaise: 1500),
        ],
        at: start.add(const Duration(hours: 3)),
      );
      // 2 salt, ₹5/item discount + 10% bill discount: grand total 4590.
      await sell(
        key: 'm4',
        product: salt,
        quantity: 2,
        itemDiscount: const Discount.fixed(500),
        billDiscount: const Discount.percent(1000),
        payments: const [
          PaymentInput(method: PaymentMethod.cash, amountPaise: 4590),
        ],
        at: start.add(const Duration(hours: 4)),
      );

      final summary = await db.dailySalesSummary(dayStartUtc(), dayEndUtc());
      expect(summary.saleCount, 4);
      expect(summary.grandTotalPaise, 2800 + 15500 + 15500 + 4590);
      expect(summary.itemDiscountPaise, 500);
      expect(summary.billDiscountPaise, 510);
      // Tax: 133 + 738 + 738 + 219.
      expect(summary.totalTaxPaise, 1828);
      expect(summary.cashPaise, 2800 + 10000 + 4590);
      expect(summary.upiPaise, 15500 + 4000);
      expect(summary.cardPaise, 1500);
      expect(summary.itemsSoldMilli, 5000);

      final metrics = await dashboardMetrics();
      expect(metrics.transactionsToday, 4);
      expect(metrics.itemsSoldToday, 5);
      expect(metrics.totalDiscountsToday.paise, 1010);
      expect(metrics.totalGstToday.paise, 1828);
      expect(metrics.cashToday.paise, 17390);
      expect(metrics.upiToday.paise, 19500);
      expect(metrics.cardToday.paise, 1500);
    });

    test('sales across local midnight: only today counts', () async {
      final start = dayStartUtc();
      // 23:30 local yesterday — before the local day.
      await sell(
        key: 'mid-1',
        product: salt,
        payments: const [
          PaymentInput(method: PaymentMethod.cash, amountPaise: 2800),
        ],
        at: start.subtract(const Duration(minutes: 30)),
      );
      // 00:30 local today — inside the local day.
      await sell(
        key: 'mid-2',
        product: salt,
        payments: const [
          PaymentInput(method: PaymentMethod.cash, amountPaise: 2800),
        ],
        at: start.add(const Duration(minutes: 30)),
      );

      final summary = await db.dailySalesSummary(dayStartUtc(), dayEndUtc());
      expect(summary.saleCount, 1);
      expect(summary.grandTotalPaise, 2800);

      // Both sales exist in history — only the day filter excludes one.
      final all = await db.recentSales();
      expect(all.total, 2);
    });

    test('historical sale outside today is excluded', () async {
      await sell(
        key: 'hist-1',
        product: salt,
        payments: const [
          PaymentInput(method: PaymentMethod.cash, amountPaise: 2800),
        ],
        at: DateTime.utc(2026, 1, 5, 10),
      );

      final today = await db.dailySalesSummary(dayStartUtc(), dayEndUtc());
      expect(today.saleCount, 0);

      final thatDay = await db.dailySalesSummary(
        DateTime.utc(2026, 1, 5),
        DateTime.utc(2026, 1, 6),
      );
      expect(thatDay.saleCount, 1);
      expect(thatDay.grandTotalPaise, 2800);
    });
  });

  group('sales history queries', () {
    test('search finds by invoice number and customer name', () async {
      final start = dayStartUtc();
      await sell(
        key: 'q1',
        product: salt,
        payments: const [
          PaymentInput(method: PaymentMethod.cash, amountPaise: 2800),
        ],
        at: start.add(const Duration(hours: 1)),
      );
      await sell(
        key: 'q2',
        product: tea,
        customerName: 'Asha',
        payments: const [
          PaymentInput(method: PaymentMethod.upi, amountPaise: 15500),
        ],
        at: start.add(const Duration(hours: 2)),
      );

      final byInvoice = await db.recentSales(query: '000002');
      expect(byInvoice.total, 1);
      expect(byInvoice.items.first.invoiceNumber, 'RVT/2026-27/000002');

      final byCustomer = await db.recentSales(query: 'Asha');
      expect(byCustomer.total, 1);
      expect(byCustomer.items.first.customerName, 'Asha');

      final none = await db.recentSales(query: 'Zzz-no-match');
      expect(none.total, 0);
    });

    test('method filter returns only matching sales', () async {
      final start = dayStartUtc();
      await sell(
        key: 'f1',
        product: salt,
        payments: const [
          PaymentInput(method: PaymentMethod.cash, amountPaise: 2800),
        ],
        at: start.add(const Duration(hours: 1)),
      );
      await sell(
        key: 'f2',
        product: tea,
        payments: const [
          PaymentInput(method: PaymentMethod.upi, amountPaise: 15500),
        ],
        at: start.add(const Duration(hours: 2)),
      );

      expect((await db.recentSales(method: 'upi')).total, 1);
      expect((await db.recentSales(method: 'cash')).total, 1);
      expect((await db.recentSales(method: 'card')).total, 0);
      expect((await db.recentSales()).total, 2);
    });

    test('date filter (provider) covers exactly the local days', () async {
      final start = dayStartUtc();
      await sell(
        key: 'd1',
        product: salt,
        payments: const [
          PaymentInput(method: PaymentMethod.cash, amountPaise: 2800),
        ],
        at: start.subtract(const Duration(minutes: 30)),
      );
      await sell(
        key: 'd2',
        product: salt,
        payments: const [
          PaymentInput(method: PaymentMethod.cash, amountPaise: 2800),
        ],
        at: start.add(const Duration(minutes: 30)),
      );

      final container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final yesterday = today.subtract(const Duration(days: 1));

      final onlyToday = await container.read(
        salesHistoryProvider(SalesHistoryFilter(from: today, to: today)).future,
      );
      expect(onlyToday.total, 1);

      final bothDays = await container.read(
        salesHistoryProvider(
          SalesHistoryFilter(from: yesterday, to: today),
        ).future,
      );
      expect(bothDays.total, 2);
    });

    test('split sale reports all methods and one stock movement', () async {
      final completed = await sell(
        key: 'sp1',
        product: tea,
        payments: const [
          PaymentInput(method: PaymentMethod.cash, amountPaise: 10000),
          PaymentInput(method: PaymentMethod.upi, amountPaise: 4000),
          PaymentInput(method: PaymentMethod.card, amountPaise: 1500),
        ],
      );

      final methods = await db.paymentMethodsBySale([completed.sale.id]);
      expect(methods[completed.sale.id], ['cash', 'upi', 'card']);

      final movements = await db.stockMovementsForSale(completed.sale.id);
      expect(movements.length, 1);
      expect(movements.first.movementType, 'sale');
      expect(movements.first.referenceType, 'sale');
      expect(movements.first.referenceId, completed.sale.id);
      expect(movements.first.quantityDeltaMilli, -1000);
      expect(
        movements.first.balanceAfterMilli,
        await db.stockBalanceMilli(tea.id),
      );
    });
  });

  group('dashboard widgets', () {
    testWidgets('empty day shows real zeros and empty states', (tester) async {
      await pumpPage(tester, const DashboardPage());

      expect(find.text("TODAY'S SALES"), findsOneWidget);
      expect(find.text('₹0.00'), findsWidgets);
      expect(find.text('No sales recorded today'), findsOneWidget);
      expect(
        find.text(
          'No sales recorded today yet. Complete a sale in POS to see '
          'figures here.',
        ),
        findsOneWidget,
      );
      expect(find.text('No sales recorded yet.'), findsOneWidget);
      expect(find.text('Recent sales'), findsOneWidget);
    });

    testWidgets('sale today shows in metrics and recent sales', (tester) async {
      await sell(
        key: 'w1',
        product: salt,
        payments: const [
          PaymentInput(method: PaymentMethod.cash, amountPaise: 2800),
        ],
        at: dayStartUtc().add(const Duration(hours: 2)),
      );
      await pumpPage(tester, const DashboardPage());

      expect(find.text('₹28.00'), findsWidgets);
      expect(find.text('1 items sold'), findsOneWidget);
      expect(find.text('RVT/2026-27/000001'), findsOneWidget);
      expect(find.textContaining('Cash'), findsWidgets);

      // Tapping the recent sale opens its detail.
      await tester.tap(find.text('RVT/2026-27/000001'));
      await tester.pumpAndSettle();
      expect(find.text('Grand total'), findsOneWidget);
      expect(find.text('Tata Salt 1 kg'), findsWidgets);
      expect(find.text('Stock ledger'), findsOneWidget);
    });
  });

  group('sales history widgets', () {
    Future<void> seedTwoSales() async {
      final start = dayStartUtc();
      await sell(
        key: 'h1',
        product: salt,
        payments: const [
          PaymentInput(method: PaymentMethod.cash, amountPaise: 2800),
        ],
        at: start.add(const Duration(hours: 1)),
      );
      await sell(
        key: 'h2',
        product: tea,
        customerName: 'Asha',
        payments: const [
          PaymentInput(method: PaymentMethod.upi, amountPaise: 15500),
        ],
        at: start.add(const Duration(hours: 2)),
      );
    }

    testWidgets('history lists sales and shows the match count', (
      tester,
    ) async {
      await seedTwoSales();
      await pumpPage(tester, const SalesHistoryPage());

      expect(find.text('RVT/2026-27/000001'), findsOneWidget);
      expect(find.text('RVT/2026-27/000002'), findsOneWidget);
      expect(find.text('2 sales match these filters'), findsOneWidget);
      expect(find.textContaining('Asha'), findsOneWidget);
    });

    testWidgets('search filters by invoice number', (tester) async {
      await seedTwoSales();
      await pumpPage(tester, const SalesHistoryPage());

      await tester.enterText(find.byType(TextField).first, '000002');
      // Debounce is 300 ms — nothing changes before it fires.
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('RVT/2026-27/000001'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      expect(find.text('RVT/2026-27/000002'), findsOneWidget);
      expect(find.text('RVT/2026-27/000001'), findsNothing);
      expect(find.text('1 sale matches these filters'), findsOneWidget);
    });

    testWidgets('method filter narrows to UPI sales', (tester) async {
      await seedTwoSales();
      await pumpPage(tester, const SalesHistoryPage());

      await tester.tap(find.byType(DropdownButton<String?>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('UPI'));
      await tester.pumpAndSettle();

      expect(find.text('RVT/2026-27/000002'), findsOneWidget);
      expect(find.text('RVT/2026-27/000001'), findsNothing);
      expect(find.text('1 sale matches these filters'), findsOneWidget);
    });

    testWidgets('empty history shows an empty state', (tester) async {
      await pumpPage(tester, const SalesHistoryPage());

      expect(find.text('No sales found'), findsOneWidget);
      expect(find.text('RVT/2026-27/000001'), findsNothing);
    });

    testWidgets('tapping a sale opens its detail', (tester) async {
      await seedTwoSales();
      await pumpPage(tester, const SalesHistoryPage());

      await tester.tap(find.text('RVT/2026-27/000002'));
      await tester.pumpAndSettle();

      expect(find.text('Tata Gold Tea 250 g'), findsWidgets);
      expect(find.text('UPI'), findsWidgets);
      expect(find.text('CGST'), findsOneWidget);
      expect(find.text('SGST'), findsOneWidget);
      expect(find.text('Grand total'), findsOneWidget);
      expect(find.text('₹155.00'), findsWidgets);
      expect(find.text('Stock ledger'), findsOneWidget);
      expect(find.textContaining('Deducted 1 units'), findsOneWidget);
    });
  });

  group('sale detail widgets', () {
    testWidgets('receipt preview shows payments, change and tax', (
      tester,
    ) async {
      // Salt ₹28 paid with ₹60 cash: ₹32 change.
      final completed = await sell(
        key: 'rd1',
        product: salt,
        payments: const [
          PaymentInput(method: PaymentMethod.cash, amountPaise: 6000),
        ],
      );
      await pumpPage(tester, SaleDetailPage(saleId: completed.sale.id));

      expect(find.text('RVT/2026-27/000001'), findsOneWidget);
      expect(find.text('Tata Salt 1 kg'), findsWidgets);
      expect(find.text('Cash'), findsWidgets);
      expect(find.text('Change due'), findsOneWidget);
      expect(find.text('₹32.00'), findsWidgets);
      expect(find.text('CGST'), findsOneWidget);
      expect(find.text('SGST'), findsOneWidget);
      expect(find.text('Intra-state (CGST + SGST)'), findsOneWidget);
      expect(find.textContaining('manual confirmation'), findsOneWidget);
      expect(find.text('Stock ledger'), findsOneWidget);
    });

    testWidgets('unknown sale id shows a not-found state', (tester) async {
      await pumpPage(tester, const SaleDetailPage(saleId: 'no-such-sale'));

      expect(find.text('Sale not found'), findsOneWidget);
    });
  });
}
