import '../../core/database/app_database.dart';
import 'package:drift/drift.dart';

class ReportData {
  final DateTime from, to;
  final int saleCount,
      grandTotalPaise,
      taxablePaise,
      cgstPaise,
      sgstPaise,
      igstPaise,
      totalTaxPaise,
      discountPaise,
      cashPaise,
      upiPaise,
      cardPaise,
      itemsSoldMilli,
      inventoryValuePaise,
      lowStockCount;
  final List<({String day, int totalPaise, int count})> byDay;
  final List<({String name, String sku, int qtyMilli, int revenuePaise})>
  topProducts;
  final List<({int rateBps, int taxablePaise, int taxPaise})> gstByRate;
  final List<
    ({String name, String sku, int stockMilli, int reorder, int valuePaise})
  >
  inventory;
  final List<Sale> sales;
  const ReportData({
    required this.from,
    required this.to,
    required this.saleCount,
    required this.grandTotalPaise,
    required this.taxablePaise,
    required this.cgstPaise,
    required this.sgstPaise,
    required this.igstPaise,
    required this.totalTaxPaise,
    required this.discountPaise,
    required this.cashPaise,
    required this.upiPaise,
    required this.cardPaise,
    required this.itemsSoldMilli,
    required this.inventoryValuePaise,
    required this.lowStockCount,
    required this.byDay,
    required this.topProducts,
    required this.gstByRate,
    required this.inventory,
    required this.sales,
  });
  int get avgBillPaise => saleCount == 0 ? 0 : grandTotalPaise ~/ saleCount;
}

class ReportService {
  final AppDatabase db;
  const ReportService(this.db);
  Future<ReportData> load(DateTime fromLocal, DateTime toLocalExclusive) async {
    final from = fromLocal.toUtc(), to = toLocalExclusive.toUtc();
    final sales =
        await (db.select(db.sales)
              ..where(
                (s) =>
                    s.createdAt.isBiggerOrEqualValue(from) &
                    s.createdAt.isSmallerThanValue(to),
              )
              ..orderBy([(s) => OrderingTerm.asc(s.createdAt)]))
            .get();
    final ids = sales.map((s) => s.id).toSet();
    final items = ids.isEmpty
        ? <SaleItem>[]
        : await (db.select(
            db.saleItems,
          )..where((i) => i.saleId.isIn(ids))).get();
    final pays = ids.isEmpty
        ? <Payment>[]
        : await (db.select(
            db.payments,
          )..where((p) => p.saleId.isIn(ids))).get();
    int sum(Iterable<int> v) => v.fold(0, (a, b) => a + b);
    final dayMap = <String, ({int total, int count})>{};
    for (final s in sales) {
      final d = s.createdAt.toLocal();
      final k =
          '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      final old = dayMap[k];
      dayMap[k] = (
        total: (old?.total ?? 0) + s.grandTotalPaise,
        count: (old?.count ?? 0) + 1,
      );
    }
    final prodMap = <String, ({String name, String sku, int qty, int rev})>{};
    for (final i in items) {
      final old = prodMap[i.sku];
      prodMap[i.sku] = (
        name: i.productName,
        sku: i.sku,
        qty: (old?.qty ?? 0) + i.quantityMilli,
        rev: (old?.rev ?? 0) + i.lineTotalPaise,
      );
    }
    final gstMap = <int, ({int taxable, int tax})>{};
    for (final i in items) {
      final tax = i.cgstPaise + i.sgstPaise + i.igstPaise;
      final old = gstMap[i.rateBps];
      gstMap[i.rateBps] = (
        taxable: (old?.taxable ?? 0) + i.taxablePaise,
        tax: (old?.tax ?? 0) + tax,
      );
    }
    final products = await db.getActiveProducts();
    final stock = await db.stockByProduct();
    final inv = [
      for (final p in products)
        (
          name: p.name,
          sku: p.sku,
          stockMilli: stock[p.id] ?? 0,
          reorder: p.reorderLevel,
          valuePaise: ((stock[p.id] ?? 0) ~/ 1000) * p.purchaseCostPaise,
        ),
    ]..sort((a, b) => a.stockMilli.compareTo(b.stockMilli));
    return ReportData(
      from: fromLocal,
      to: toLocalExclusive,
      saleCount: sales.length,
      grandTotalPaise: sum(sales.map((s) => s.grandTotalPaise)),
      taxablePaise: sum(sales.map((s) => s.taxablePaise)),
      cgstPaise: sum(sales.map((s) => s.cgstPaise)),
      sgstPaise: sum(sales.map((s) => s.sgstPaise)),
      igstPaise: sum(sales.map((s) => s.igstPaise)),
      totalTaxPaise: sum(sales.map((s) => s.totalTaxPaise)),
      discountPaise: sum(
        sales.map((s) => s.itemDiscountPaise + s.billDiscountPaise),
      ),
      cashPaise: sum(
        pays.where((p) => p.method == 'cash').map((p) => p.amountPaise),
      ),
      upiPaise: sum(
        pays.where((p) => p.method == 'upi').map((p) => p.amountPaise),
      ),
      cardPaise: sum(
        pays.where((p) => p.method == 'card').map((p) => p.amountPaise),
      ),
      itemsSoldMilli: sum(items.map((i) => i.quantityMilli)),
      inventoryValuePaise: sum(inv.map((e) => e.valuePaise)),
      lowStockCount: inv
          .where((e) => (e.stockMilli ~/ 1000) <= e.reorder)
          .length,
      byDay: [
        for (final e in dayMap.entries)
          (day: e.key, totalPaise: e.value.total, count: e.value.count),
      ],
      topProducts:
          (prodMap.values
                  .map(
                    (e) => (
                      name: e.name,
                      sku: e.sku,
                      qtyMilli: e.qty,
                      revenuePaise: e.rev,
                    ),
                  )
                  .toList()
                ..sort((a, b) => b.revenuePaise.compareTo(a.revenuePaise)))
              .take(10)
              .toList(),
      gstByRate: [
        for (final e in gstMap.entries)
          (
            rateBps: e.key,
            taxablePaise: e.value.taxable,
            taxPaise: e.value.tax,
          ),
      ]..sort((a, b) => a.rateBps.compareTo(b.rateBps)),
      inventory: inv,
      sales: sales,
    );
  }
}

String _csvCell(Object? v) {
  final s = '${v ?? ''}';
  return s.contains(RegExp('[",\n]')) ? '"${s.replaceAll('"', '""')}"' : s;
}

String reportCsv(ReportData r) {
  final b = StringBuffer('section,key,value\n');
  void row(String s, Object k, Object v) =>
      b.writeln([s, k, v].map(_csvCell).join(','));
  row('summary', 'from', r.from.toIso8601String());
  row('summary', 'to', r.to.toIso8601String());
  row('summary', 'sales_count', r.saleCount);
  row('summary', 'grand_total_paise', r.grandTotalPaise);
  row('summary', 'taxable_paise', r.taxablePaise);
  row('summary', 'cgst_paise', r.cgstPaise);
  row('summary', 'sgst_paise', r.sgstPaise);
  row('summary', 'igst_paise', r.igstPaise);
  row('summary', 'discount_paise', r.discountPaise);
  row('payment', 'cash_paise', r.cashPaise);
  row('payment', 'upi_manual_paise', r.upiPaise);
  row('payment', 'card_manual_paise', r.cardPaise);
  for (final d in r.byDay) {
    row('sales_by_day', d.day, '${d.totalPaise};count=${d.count}');
  }
  for (final g in r.gstByRate) {
    row(
      'gst_by_rate_bps',
      g.rateBps,
      'taxable=${g.taxablePaise};tax=${g.taxPaise}',
    );
  }
  for (final p in r.topProducts) {
    row(
      'top_product',
      p.sku,
      '${p.name};qty_milli=${p.qtyMilli};revenue_paise=${p.revenuePaise}',
    );
  }
  for (final i in r.inventory) {
    row(
      'inventory',
      i.sku,
      '${i.name};stock_milli=${i.stockMilli};reorder=${i.reorder};value_paise=${i.valuePaise}',
    );
  }
  for (final s in r.sales) {
    row(
      'sale',
      s.invoiceNumber,
      '${s.createdAt.toIso8601String()};total_paise=${s.grandTotalPaise};tax_paise=${s.totalTaxPaise}',
    );
  }
  return b.toString();
}
