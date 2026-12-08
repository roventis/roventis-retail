import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/theme/tokens.dart';
import '../../core/database/app_database.dart';
import '../../core/money/money.dart';
import '../../shared/widgets/app_widgets.dart';
import '../checkout/checkout_service.dart';
import '../checkout/receipt.dart';
import 'receipt_preview_page.dart';

/// Shown only after [CheckoutService.completeCheckout] has returned the
/// persisted [CompletedSale] — every figure here comes from the saved
/// sale, items and payments, never from the (now cleared) cart.
class SaleCompletionPage extends StatelessWidget {
  final CompletedSale completed;
  final Store? store;

  const SaleCompletionPage({
    super.key,
    required this.completed,
    required this.store,
  });

  @override
  Widget build(BuildContext context) {
    final sale = completed.sale;
    final date = DateFormat('dd MMM yyyy, hh:mm a').format(sale.createdAt);
    final tendered = completed.payments.fold<int>(
      0,
      (a, p) => a + p.amountPaise,
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Sale completed')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(
                  Icons.check_circle_outline,
                  size: 56,
                  color: AppColors.success,
                ),
                const SizedBox(height: AppSpacing.md),
                const Text(
                  'Sale completed',
                  style: AppText.h1,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  sale.invoiceNumber,
                  style: AppText.moneyLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  '$date · ${sale.paymentStatus} · ${sale.saleStatus}',
                  style: AppText.bodySmall,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.xl),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Column(
                      children: [
                        for (final item in completed.items)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: AppSpacing.xs,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${item.productName} × ${item.quantityMilli ~/ 1000}',
                                    style: AppText.body,
                                  ),
                                ),
                                Text(
                                  Money(item.lineTotalPaise).format(),
                                  style: AppText.body,
                                ),
                              ],
                            ),
                          ),
                        const Divider(),
                        _row('Subtotal', Money(sale.subtotalPaise).format()),
                        if (sale.itemDiscountPaise > 0 ||
                            sale.billDiscountPaise > 0)
                          _row(
                            'Discounts',
                            '−${Money(sale.itemDiscountPaise + sale.billDiscountPaise).format()}',
                          ),
                        if (sale.cgstPaise > 0)
                          _row('CGST', Money(sale.cgstPaise).format()),
                        if (sale.sgstPaise > 0)
                          _row('SGST', Money(sale.sgstPaise).format()),
                        if (sale.igstPaise > 0)
                          _row('IGST', Money(sale.igstPaise).format()),
                        _row('Total GST', Money(sale.totalTaxPaise).format()),
                        const Divider(),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('TOTAL', style: AppText.h2),
                            Text(
                              Money(sale.grandTotalPaise).format(),
                              style: AppText.moneyLarge,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Column(
                      children: [
                        for (final payment in completed.payments)
                          _row(
                            _paymentLabel(payment.method),
                            Money(payment.amountPaise).format(),
                          ),
                        _row('Tendered', Money(tendered).format()),
                        if (completed.changeDuePaise > 0)
                          _row(
                            'Change due',
                            Money(completed.changeDuePaise).format(),
                            valueColor: AppColors.success,
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),
                AppButton(
                  label: 'New sale',
                  icon: Icons.point_of_sale_outlined,
                  onPressed: () => Navigator.of(context).pop(true),
                ),
                const SizedBox(height: AppSpacing.sm),
                AppButton(
                  label: 'View invoice',
                  kind: AppButtonKind.secondary,
                  icon: Icons.receipt_outlined,
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ReceiptPreviewPage(
                          receipt: ReceiptModel.fromCompletedSale(
                            store: store,
                            completed: completed,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(String label, String value, {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: AppText.body),
          Text(
            value,
            style: AppText.body.copyWith(
              fontWeight: FontWeight.w600,
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }

  String _paymentLabel(String method) => switch (method) {
    'cash' => 'Cash',
    'upi' => 'UPI',
    'card' => 'Card',
    _ => method,
  };
}
