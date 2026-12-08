import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/database/app_database.dart';
import '../core/money/money.dart';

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
// are honestly zero in Phase 1: the sales tables do not exist until Phase 3.
// ---------------------------------------------------------------------------

class DashboardMetrics {
  final Money todaySales;
  final int transactionsToday;
  final int itemsSoldToday;
  final Money inventoryValue;
  final int productCount;
  final int lowStockCount;
  final List<String> lowStockNames;
  final Map<String, Money> inventoryValueByCategory;
  final bool isDemo;

  const DashboardMetrics({
    required this.todaySales,
    required this.transactionsToday,
    required this.itemsSoldToday,
    required this.inventoryValue,
    required this.productCount,
    required this.lowStockCount,
    required this.lowStockNames,
    required this.inventoryValueByCategory,
    required this.isDemo,
  });
}

final dashboardMetricsProvider = FutureProvider<DashboardMetrics>((ref) async {
  final db = ref.watch(databaseProvider);
  final products = await db.getActiveProducts();
  final categories = await db.getActiveCategories();
  final stock = await db.stockByProduct();
  final demo = await db.getSetting('demo_mode') == '1';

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
    // Phase 1: no sales tables yet — these are real zeros, labelled as such
    // in the UI ("Sales start in Phase 3").
    todaySales: const Money.zero(),
    transactionsToday: 0,
    itemsSoldToday: 0,
    inventoryValue: Money(inventoryPaise),
    productCount: products.length,
    lowStockCount: lowStock,
    lowStockNames: lowNames,
    inventoryValueByCategory: {
      for (final e in byCategory.entries) e.key: Money(e.value),
    },
    isDemo: demo,
  );
});
