import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/database/app_database.dart';
import '../core/money/money.dart';
import '../features/checkout/receipt.dart';

/// The single database instance for the app.
final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(() => db.close());
  return db;
});

/// First-run initialisation: creates the DB and seeds the DEMO dataset
/// exactly once. The app shows a splash until this completes.
final appInitProvider = FutureProvider<void>((ref) async {
  final db = ref.watch(databaseProvider);
  await db.seedIfEmpty();
});

final themeModeProvider = StateProvider<ThemeMode>((ref) => ThemeMode.system);

/// Tax rate (basis points) per tax-profile id, for cart totals.
final taxRatesProvider = FutureProvider<Map<String, int>>((ref) async {
  final db = ref.watch(databaseProvider);
  final profiles = await db.getTaxProfiles();
  return {for (final t in profiles) t.id: t.rateBps};
});

// ---------------------------------------------------------------------------
// Dashboard metrics — computed from REAL database queries. Sales figures
// come from the persisted sales tables (Phase 3): the daily summary for
// the current local day plus the most recent sales.
// ---------------------------------------------------------------------------

class DashboardMetrics {
  final Money todaySales;
  final int transactionsToday;
  final int itemsSoldToday;
  final Money totalDiscountsToday;
  final Money totalGstToday;
  final Money cashToday;
  final Money upiToday;
  final Money cardToday;
  final Money inventoryValue;
  final int productCount;
  final int lowStockCount;
  final List<String> lowStockNames;
  final Map<String, Money> inventoryValueByCategory;
  final List<Sale> recentSales;
  final Map<String, List<String>> recentPaymentMethods;
  final bool isDemo;

  const DashboardMetrics({
    required this.todaySales,
    required this.transactionsToday,
    required this.itemsSoldToday,
    required this.totalDiscountsToday,
    required this.totalGstToday,
    required this.cashToday,
    required this.upiToday,
    required this.cardToday,
    required this.inventoryValue,
    required this.productCount,
    required this.lowStockCount,
    required this.lowStockNames,
    required this.inventoryValueByCategory,
    required this.recentSales,
    required this.recentPaymentMethods,
    required this.isDemo,
  });
}

/// Local-day boundaries as UTC instants: local midnight to local midnight.
/// Sales are stored in UTC, so the conversion must happen here — a raw
/// UTC day would misattribute evening/morning sales in IST.
({DateTime startUtc, DateTime endUtc}) localDayRangeUtc(DateTime now) {
  final startLocal = DateTime(now.year, now.month, now.day);
  final endLocal = startLocal.add(const Duration(days: 1));
  return (startUtc: startLocal.toUtc(), endUtc: endLocal.toUtc());
}

final dashboardMetricsProvider = FutureProvider<DashboardMetrics>((ref) async {
  final db = ref.watch(databaseProvider);
  final products = await db.getActiveProducts();
  final categories = await db.getActiveCategories();
  final stock = await db.stockByProduct();
  final demo = await db.getSetting('demo_mode') == '1';

  final day = localDayRangeUtc(DateTime.now());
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
    final qtyMilli = stock[product.id] ?? 0;
    final qtyUnits = qtyMilli ~/ 1000;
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
});

// ---------------------------------------------------------------------------
// Sales history — paged, filtered list of persisted sales. [from]/[to] are
// local calendar dates (inclusive); they are converted to UTC instants
// here so a date filter means the same day in the shop's timezone.
// ---------------------------------------------------------------------------

class SalesHistoryFilter {
  final String query;
  final DateTime? from;
  final DateTime? to;
  final String? method; // cash | upi | card, null = all
  final int limit;

  const SalesHistoryFilter({
    this.query = '',
    this.from,
    this.to,
    this.method,
    this.limit = 25,
  });

  @override
  bool operator ==(Object other) =>
      other is SalesHistoryFilter &&
      other.query == query &&
      other.from == from &&
      other.to == to &&
      other.method == method &&
      other.limit == limit;

  @override
  int get hashCode => Object.hash(query, from, to, method, limit);
}

class SalesHistoryPageData {
  final List<Sale> items;
  final int total;
  final Map<String, List<String>> paymentMethods;

  const SalesHistoryPageData({
    required this.items,
    required this.total,
    required this.paymentMethods,
  });
}

final salesHistoryProvider =
    FutureProvider.family<SalesHistoryPageData, SalesHistoryFilter>((
      ref,
      filter,
    ) async {
      final db = ref.watch(databaseProvider);
      final fromUtc = filter.from == null
          ? null
          : DateTime(
              filter.from!.year,
              filter.from!.month,
              filter.from!.day,
            ).toUtc();
      final toUtc = filter.to == null
          ? null
          : DateTime(
              filter.to!.year,
              filter.to!.month,
              filter.to!.day,
            ).add(const Duration(days: 1)).toUtc();
      final result = await db.recentSales(
        limit: filter.limit,
        query: filter.query,
        from: fromUtc,
        to: toUtc,
        method: filter.method,
      );
      final methods = await db.paymentMethodsBySale(
        result.items.map((s) => s.id),
      );
      return SalesHistoryPageData(
        items: result.items,
        total: result.total,
        paymentMethods: methods,
      );
    });

/// Receipt (persisted snapshots only) for one sale, or null when the sale
/// does not exist.
final saleReceiptProvider = FutureProvider.family<ReceiptModel?, String>((
  ref,
  saleId,
) async {
  final db = ref.watch(databaseProvider);
  return ReceiptModel.load(db, saleId);
});

/// One sale's stock movements with the product name resolved, so the
/// detail page can show what the ledger deducted. Record order matches
/// the ledger (oldest first).
final saleStockMovementsProvider =
    FutureProvider.family<
      List<({StockMovement movement, String productName})>,
      String
    >((ref, saleId) async {
      final db = ref.watch(databaseProvider);
      final movements = await db.stockMovementsForSale(saleId);
      final out = <({StockMovement movement, String productName})>[];
      for (final m in movements) {
        final product = await (db.select(
          db.products,
        )..where((p) => p.id.equals(m.productId))).getSingleOrNull();
        out.add((movement: m, productName: product?.name ?? m.productId));
      }
      return out;
    });
