import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../app/providers.dart';
import '../../app/theme/tokens.dart';
import '../../core/database/app_database.dart';
import '../../core/money/money.dart';
import '../../shared/widgets/app_widgets.dart';

/// Inventory — live stock from the append-only ledger, low-stock
/// highlighting, and manual stock adjustment (in/out) with a note.
/// Every adjustment writes a stock movement; nothing edits history.
class InventoryPage extends ConsumerStatefulWidget {
  const InventoryPage({super.key});
  @override
  ConsumerState<InventoryPage> createState() => _InventoryPageState();
}

class _InventoryPageState extends ConsumerState<InventoryPage> {
  String _query = '';
  int _tick = 0;

  Future<void> _adjust(Product p, int currentMilli) async {
    final qtyCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    var inbound = true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('Adjust stock — ${p.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('Stock in')),
                  ButtonSegment(value: false, label: Text('Stock out')),
                ],
                selected: {inbound},
                onSelectionChanged: (s) => setLocal(() => inbound = s.first),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: qtyCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Quantity (units)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(labelText: 'Note (optional)'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final qty = int.tryParse(qtyCtrl.text.trim()) ?? 0;
    if (qty <= 0) return;
    final db = ref.read(databaseProvider);
    final store = await db.getStore();
    if (store == null) return;
    final delta = (inbound ? qty : -qty) * 1000;
    await db
        .into(db.stockMovements)
        .insert(
          StockMovementsCompanion.insert(
            id: const Uuid().v4(),
            storeId: store.id,
            productId: p.id,
            movementType: inbound ? 'in' : 'adjustment',
            quantityDeltaMilli: delta,
            balanceAfterMilli: currentMilli + delta,
            note: Value(
              noteCtrl.text.trim().isEmpty ? null : noteCtrl.text.trim(),
            ),
            createdAt: DateTime.now().toUtc(),
          ),
        );
    if (mounted) setState(() => _tick++);
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(databaseProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Inventory')),
      body: FutureBuilder(
        key: ValueKey(_tick),
        future: () async {
          final products = await db.getActiveProducts();
          final stock = await db.stockByProduct();
          return (products, stock);
        }(),
        builder: (context, snap) {
          if (!snap.hasData) {
            return const LoadingState(message: 'Loading inventory…');
          }
          final (products, stock) = snap.data!;
          final rows =
              products
                  .where(
                    (p) =>
                        _query.isEmpty ||
                        p.name.toLowerCase().contains(_query) ||
                        p.sku.toLowerCase().contains(_query),
                  )
                  .toList()
                ..sort(
                  (a, b) => (stock[a.id] ?? 0).compareTo(stock[b.id] ?? 0),
                );
          final value = rows.fold<int>(
            0,
            (a, p) => a + ((stock[p.id] ?? 0) ~/ 1000) * p.purchaseCostPaise,
          );
          final low = rows
              .where((p) => ((stock[p.id] ?? 0) ~/ 1000) <= p.reorderLevel)
              .length;
          return SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1100),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 16,
                      runSpacing: 16,
                      children: [
                        _kpi('Products', '${rows.length}'),
                        _kpi('Inventory value (cost)', Money(value).format()),
                        _kpi('Low stock', '$low'),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xl),
                    TextField(
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Search product or SKU',
                      ),
                      onChanged: (v) =>
                          setState(() => _query = v.trim().toLowerCase()),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    Card(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: DataTable(
                          columns: const [
                            DataColumn(label: Text('Product')),
                            DataColumn(label: Text('SKU')),
                            DataColumn(label: Text('Stock')),
                            DataColumn(label: Text('Reorder')),
                            DataColumn(label: Text('Value')),
                            DataColumn(label: Text('')),
                          ],
                          rows: [
                            for (final p in rows)
                              DataRow(
                                cells: [
                                  DataCell(Text(p.name)),
                                  DataCell(Text(p.sku)),
                                  DataCell(
                                    Text(
                                      '${(stock[p.id] ?? 0) ~/ 1000}',
                                      style: TextStyle(
                                        color:
                                            ((stock[p.id] ?? 0) ~/ 1000) <=
                                                p.reorderLevel
                                            ? AppColors.danger
                                            : null,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  DataCell(Text('${p.reorderLevel}')),
                                  DataCell(
                                    Text(
                                      Money(
                                        ((stock[p.id] ?? 0) ~/ 1000) *
                                            p.purchaseCostPaise,
                                      ).format(),
                                    ),
                                  ),
                                  DataCell(
                                    TextButton(
                                      onPressed: () =>
                                          _adjust(p, stock[p.id] ?? 0),
                                      child: const Text('Adjust'),
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _kpi(String label, String value) => SizedBox(
    width: 240,
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: AppText.bodySmall),
            const SizedBox(height: 4),
            Text(value, style: AppText.money),
          ],
        ),
      ),
    ),
  );
}
