import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme/tokens.dart';
import '../../shared/widgets/app_widgets.dart';
import '../printing/receipt_pdf.dart';
import 'receipt_preview.dart';
import 'sale_format.dart';

/// Detail for one persisted sale: receipt preview from snapshots plus the
/// stock-ledger movements the sale wrote. Read-only — no refund,
/// cancellation or deletion in Phase 3.
class SaleDetailPage extends ConsumerWidget {
  final String saleId;

  const SaleDetailPage({super.key, required this.saleId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final receipt = ref.watch(saleReceiptProvider(saleId));
    final movements = ref.watch(saleStockMovementsProvider(saleId));

    return Scaffold(
      appBar: AppBar(title: const Text('Sale details')),
      body: receipt.when(
        loading: () => const LoadingState(message: 'Loading sale…'),
        error: (e, _) => ErrorState(
          message: 'Could not load this sale.',
          onRetry: () => ref.invalidate(saleReceiptProvider(saleId)),
        ),
        data: (receipt) {
          if (receipt == null) {
            return const EmptyState(
              icon: Icons.receipt_long_outlined,
              title: 'Sale not found',
              message:
                  'This sale may have been recorded in a different store '
                  'database, or the link is wrong.',
            );
          }
          return SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.pagePaddingMobile),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ReceiptPreview(receipt: receipt),
                const SizedBox(height: AppSpacing.lg),
                ReceiptPrintButtons(receipt: receipt),
                const SizedBox(height: AppSpacing.sectionGap),
                const Text('Stock ledger', style: AppText.h2),
                const SizedBox(height: AppSpacing.xs),
                const Text(
                  'Stock deducted by this sale, from the append-only ledger.',
                  style: AppText.bodySmall,
                ),
                const SizedBox(height: AppSpacing.md),
                movements.when(
                  loading: () =>
                      const LoadingState(message: 'Loading stock movements…'),
                  error: (e, _) => ErrorState(
                    message: 'Could not load stock movements.',
                    onRetry: () =>
                        ref.invalidate(saleStockMovementsProvider(saleId)),
                  ),
                  data: (rows) {
                    if (rows.isEmpty) {
                      return const Text(
                        'No stock movements recorded for this sale.',
                        style: AppText.bodySmall,
                      );
                    }
                    return Card(
                      child: Column(
                        children: [
                          for (final row in rows)
                            ListTile(
                              leading: const Icon(
                                Icons.remove_circle_outline,
                                color: AppColors.danger,
                              ),
                              title: Text(row.productName, style: AppText.body),
                              subtitle: Text(
                                'Deducted '
                                '${formatQuantityMilli(-row.movement.quantityDeltaMilli)} '
                                'units · Balance after: '
                                '${formatQuantityMilli(row.movement.balanceAfterMilli)} units',
                                style: AppText.bodySmall,
                              ),
                              trailing: Text(
                                formatSaleDateTime(row.movement.createdAt),
                                style: AppText.bodySmall,
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
