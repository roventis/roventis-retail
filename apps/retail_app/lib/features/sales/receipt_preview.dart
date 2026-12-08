import 'package:flutter/material.dart';

import '../../app/theme/tokens.dart';
import '../../core/money/money.dart';
import '../../features/checkout/receipt.dart';
import 'sale_format.dart';

/// On-screen receipt preview, built ONLY from a persisted [ReceiptModel]
/// (sale + item + payment snapshots and the store row). No printing in
/// Phase 3; this is the input for Phase 5 printing.
class ReceiptPreview extends StatelessWidget {
  final ReceiptModel receipt;

  const ReceiptPreview({super.key, required this.receipt});

  @override
  Widget build(BuildContext context) {
    final sale = receipt.sale;
    final store = receipt.store;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (store != null) ...[
              Text(store.name, style: AppText.h1),
              if (store.address != null)
                Text(store.address!, style: AppText.bodySmall),
              if (store.phone != null)
                Text(store.phone!, style: AppText.bodySmall),
              if (store.gstin != null)
                Text('GSTIN: ${store.gstin!}', style: AppText.bodySmall),
              const SizedBox(height: AppSpacing.md),
            ],
            const Divider(),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Invoice', style: AppText.h3),
                Text(sale.invoiceNumber, style: AppText.h3),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(formatSaleDateTime(sale.createdAt), style: AppText.bodySmall),
            if (sale.customerName != null)
              Text('Customer: ${sale.customerName!}', style: AppText.body),
            Text(receipt.supplyLabel, style: AppText.bodySmall),
            const SizedBox(height: AppSpacing.md),
            const Divider(),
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
                          '${formatQuantityMilli(item.quantityMilli)} × '
                          '${Money(item.unitPricePaise).format()}'
                          '${item.sku.isNotEmpty ? ' · ${item.sku}' : ''}',
                          style: AppText.bodySmall,
                        ),
                        if (item.discountPaise > 0)
                          Text(
                            'Discount: −${Money(item.discountPaise).format()}',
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
            const Divider(),
            _totalRow('Subtotal', Money(sale.subtotalPaise)),
            if (sale.itemDiscountPaise > 0)
              _totalRow('Item discount', Money(-sale.itemDiscountPaise)),
            if (sale.billDiscountPaise > 0)
              _totalRow('Bill discount', Money(-sale.billDiscountPaise)),
            _totalRow('Taxable value', Money(sale.taxablePaise)),
            if (sale.cgstPaise > 0) _totalRow('CGST', Money(sale.cgstPaise)),
            if (sale.sgstPaise > 0) _totalRow('SGST', Money(sale.sgstPaise)),
            if (sale.igstPaise > 0) _totalRow('IGST', Money(sale.igstPaise)),
            _totalRow('Total GST', Money(sale.totalTaxPaise)),
            if (sale.roundOffPaise != 0)
              _totalRow('Round off', Money(sale.roundOffPaise)),
            const SizedBox(height: AppSpacing.sm),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Grand total', style: AppText.h2),
                Text(
                  Money(sale.grandTotalPaise).format(),
                  style: AppText.money,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            const Divider(),
            const Text('Payment', style: AppText.h3),
            const SizedBox(height: AppSpacing.sm),
            for (final payment in receipt.payments) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    paymentMethodLabel(payment.method) +
                        (payment.reference != null
                            ? ' (${payment.reference!})'
                            : ''),
                    style: AppText.body,
                  ),
                  Text(
                    Money(payment.amountPaise).format(),
                    style: AppText.body,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
            ],
            _totalRow('Tendered', Money(receipt.tenderedPaise)),
            if (receipt.changeDuePaise > 0)
              _totalRow('Change due', Money(receipt.changeDuePaise)),
            const SizedBox(height: AppSpacing.md),
            const Text(
              'UPI and card payments are recorded on manual confirmation '
              'by the cashier — no bank or gateway verification is claimed.',
              style: AppText.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _totalRow(String label, Money value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: AppText.body),
          Text(value.format(), style: AppText.body),
        ],
      ),
    );
  }
}
