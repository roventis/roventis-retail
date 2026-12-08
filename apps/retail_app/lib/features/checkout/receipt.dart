import '../../core/database/app_database.dart';
import 'checkout_service.dart';

/// Receipt / invoice data model — built ONLY from persisted sale snapshots
/// (plus the store row), never from live product data, so a receipt always
/// shows what was actually sold, even after products or tax profiles change.
/// No printing in Phase 3; this model feeds the on-screen receipt preview
/// and is the input for Phase 5 printing.
class ReceiptModel {
  final Store? store;
  final Sale sale;
  final List<SaleItem> items;
  final List<Payment> payments;
  final int changeDuePaise;

  const ReceiptModel({
    required this.store,
    required this.sale,
    required this.items,
    required this.payments,
    required this.changeDuePaise,
  });

  factory ReceiptModel.fromCompletedSale({
    required Store? store,
    required CompletedSale completed,
  }) {
    return ReceiptModel(
      store: store,
      sale: completed.sale,
      items: completed.items,
      payments: completed.payments,
      changeDuePaise: completed.changeDuePaise,
    );
  }

  /// Load a persisted sale's receipt by id. Returns null when the sale
  /// does not exist.
  static Future<ReceiptModel?> load(AppDatabase db, String saleId) async {
    final sale = await (db.select(
      db.sales,
    )..where((s) => s.id.equals(saleId))).getSingleOrNull();
    if (sale == null) return null;
    final items = await db.saleItemsForSale(saleId);
    final payments = await db.paymentsForSale(saleId);
    final store = await db.getStore();
    final cash = payments
        .where((p) => p.method == 'cash')
        .fold<int>(0, (a, p) => a + p.amountPaise);
    final nonCash = payments
        .where((p) => p.method != 'cash')
        .fold<int>(0, (a, p) => a + p.amountPaise);
    final change = cash - (sale.grandTotalPaise - nonCash);
    return ReceiptModel(
      store: store,
      sale: sale,
      items: items,
      payments: payments,
      changeDuePaise: change > 0 ? change : 0,
    );
  }

  int get tenderedPaise => payments.fold<int>(0, (a, p) => a + p.amountPaise);

  bool get isInterState => sale.supplyType == 'inter';

  String get supplyLabel =>
      isInterState ? 'Inter-state (IGST)' : 'Intra-state (CGST + SGST)';
}
