import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/theme/tokens.dart';
import '../../core/money/money.dart';
import '../checkout/receipt.dart';

/// On-screen receipt / tax-invoice preview, built ONLY from persisted
/// sale snapshots ([ReceiptModel]) — never from live product data, so it
/// always shows what was actually sold. No printing in Phase 3; this is
/// the input for Phase 5 printing.
class ReceiptPreviewPage extends StatelessWidget {
  final ReceiptModel receipt;

  const ReceiptPreviewPage({super.key, required this.receipt});

  @override
  Widget build(BuildContext context) {
    final sale = receipt.sale;
    final store = receipt.store;
    final date = DateFormat('dd MMM yyyy, hh:mm a').format(sale.createdAt);

    return Scaffold(
      appBar: AppBar(title: const Text('Invoice')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (store != null) ...[
                      Text(store.name, style: AppText.h2),
                      if (store.address != null)
                        Text(store.address!, style: AppText.bodySmall),
                      if (store.gstin != null)
                        Text('GSTIN: ${store.gstin}', style: AppText.bodySmall),
                      if (store.phone != null)
                        Text('Phone: ${store.phone}', style: AppText.bodySmall),
                      const Divider(height: AppSpacing.xl),
                    ],
                    const Text('TAX INVOICE', style: AppText.h2),
                    const SizedBox(height: AppSpacing.sm),
                    _row('Invoice', sale.invoiceNumber),
                    _row('Date', date),
                    _row('Supply', receipt.supplyLabel),
                    if (sale.customerName != null)
                      _row('Customer', sale.customerName!),
                    if (sale.customerStateCode != null)
                      _row('Customer state', sale.customerStateCode!),
                    const Divider(height: AppSpacing.xl),
                    for (final item in receipt.items) ...[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(item.productName, style: AppText.body),
                                Text(
                                  '${item.sku} · ${Money(item.unitPricePaise).format()} × ${item.quantityMilli ~/ 1000}',
                                  style: AppText.bodySmall,
                                ),
                                if (item.hsn != null)
                                  Text(
                                    'HSN: ${item.hsn}',
                                    style: AppText.bodySmall,
                                  ),
                              ],
                            ),
                          ),
                          Text(
                            Money(item.lineTotalPaise).format(),
                            style: AppText.body,
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                    ],
                    const Divider(height: AppSpacing.xl),
                    _row('Subtotal', Money(sale.subtotalPaise).format()),
                    if (sale.itemDiscountPaise > 0)
                      _row(
                        'Item discount',
                        '−${Money(sale.itemDiscountPaise).format()}',
                      ),
                    if (sale.billDiscountPaise > 0)
                      _row(
                        'Bill discount',
                        '−${Money(sale.billDiscountPaise).format()}',
                      ),
                    _row('Taxable value', Money(sale.taxablePaise).format()),
                    if (sale.cgstPaise > 0)
                      _row('CGST', Money(sale.cgstPaise).format()),
                    if (sale.sgstPaise > 0)
                      _row('SGST', Money(sale.sgstPaise).format()),
                    if (sale.igstPaise > 0)
                      _row('IGST', Money(sale.igstPaise).format()),
                    _row('Total GST', Money(sale.totalTaxPaise).format()),
                    const Divider(height: AppSpacing.xl),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('GRAND TOTAL', style: AppText.h2),
                        Text(
                          Money(sale.grandTotalPaise).format(),
                          style: AppText.moneyLarge,
                        ),
                      ],
                    ),
                    const Divider(height: AppSpacing.xl),
                    for (final payment in receipt.payments)
                      _row(
                        _paymentLabel(payment.method),
                        Money(payment.amountPaise).format(),
                        suffix: payment.reference == null
                            ? null
                            : 'Ref: ${payment.reference}',
                      ),
                    _row('Tendered', Money(receipt.tenderedPaise).format()),
                    if (receipt.changeDuePaise > 0)
                      _row(
                        'Change due',
                        Money(receipt.changeDuePaise).format(),
                      ),
                    const SizedBox(height: AppSpacing.lg),
                    const Text(
                      'UPI and card payments were recorded as manually '
                      'confirmed by the cashier; no bank or payment '
                      'gateway verification was performed. Business owners '
                      'must validate GST classifications and rules with a '
                      'qualified tax professional. Printing arrives in '
                      'Phase 5.',
                      style: AppText.caption,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(String label, String value, {String? suffix}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: AppText.body),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(value, style: AppText.body),
              if (suffix != null) Text(suffix, style: AppText.bodySmall),
            ],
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
