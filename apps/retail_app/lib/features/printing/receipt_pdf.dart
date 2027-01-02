import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../../core/money/money.dart';
import '../checkout/receipt.dart';
import '../sales/sale_format.dart';

/// Receipt printing: 80mm thermal-style PDF + A4 tax invoice PDF.
/// Uses the OS print dialog (printing package) — works with any
/// printer the OS knows, including thermal receipt printers set to
/// 80mm. No printer is claimed tested until used on real hardware.
Future<Uint8List> buildReceiptPdf(ReceiptModel r, {bool a4 = false}) async {
  final fontData = await rootBundle.load('assets/fonts/Inter-Variable.ttf');
  final inter = pw.Font.ttf(fontData);
  final doc = pw.Document(
    theme: pw.ThemeData.withFont(base: inter, bold: inter),
  );
  final sale = r.sale;
  final store = r.store;
  final format = a4
      ? PdfPageFormat.a4
      : const PdfPageFormat(
          80 * PdfPageFormat.mm,
          297 * PdfPageFormat.mm,
          marginAll: 4 * PdfPageFormat.mm,
        );
  pw.Widget row(String a, String b, {bool bold = false}) => pw.Row(
    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
    children: [
      pw.Expanded(
        child: pw.Text(
          a,
          style: pw.TextStyle(
            fontSize: a4 ? 11 : 9,
            fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          ),
        ),
      ),
      pw.Text(
        b,
        style: pw.TextStyle(
          fontSize: a4 ? 11 : 9,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        ),
      ),
    ],
  );
  doc.addPage(
    pw.Page(
      pageFormat: format,
      build: (ctx) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Center(
            child: pw.Text(
              store?.name ?? 'Roventis Retail',
              style: pw.TextStyle(
                fontSize: a4 ? 20 : 14,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ),
          if (store?.address != null)
            pw.Center(
              child: pw.Text(
                store!.address!,
                style: const pw.TextStyle(fontSize: 9),
              ),
            ),
          if (store?.phone != null)
            pw.Center(
              child: pw.Text(
                store!.phone!,
                style: const pw.TextStyle(fontSize: 9),
              ),
            ),
          if (store?.gstin != null)
            pw.Center(
              child: pw.Text(
                'GSTIN: ${store!.gstin}',
                style: const pw.TextStyle(fontSize: 9),
              ),
            ),
          pw.SizedBox(height: 6),
          pw.Center(
            child: pw.Text(
              a4 ? 'TAX INVOICE' : 'RECEIPT',
              style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            ),
          ),
          pw.Divider(),
          row('Invoice', sale.invoiceNumber, bold: true),
          row(
            'Date',
            DateFormat('dd MMM yyyy, hh:mm a').format(sale.createdAt.toLocal()),
          ),
          if (sale.customerName != null) row('Customer', sale.customerName!),
          row('Supply', r.supplyLabel),
          pw.Divider(),
          for (final i in r.items) ...[
            row(i.productName, Money(i.lineTotalPaise).format()),
            pw.Text(
              '  ${formatQuantityMilli(i.quantityMilli)} x ${Money(i.unitPricePaise).format()}'
              '${i.hsn != null ? '  HSN ${i.hsn}' : ''}  GST ${i.rateBps / 100}%',
              style: const pw.TextStyle(fontSize: 8),
            ),
            if (i.discountPaise > 0)
              pw.Text(
                '  Discount -${Money(i.discountPaise).format()}',
                style: const pw.TextStyle(fontSize: 8),
              ),
          ],
          pw.Divider(),
          row('Subtotal', Money(sale.subtotalPaise).format()),
          if (sale.itemDiscountPaise + sale.billDiscountPaise > 0)
            row(
              'Discounts',
              '-${Money(sale.itemDiscountPaise + sale.billDiscountPaise).format()}',
            ),
          row('Taxable value', Money(sale.taxablePaise).format()),
          if (sale.cgstPaise > 0) row('CGST', Money(sale.cgstPaise).format()),
          if (sale.sgstPaise > 0) row('SGST', Money(sale.sgstPaise).format()),
          if (sale.igstPaise > 0) row('IGST', Money(sale.igstPaise).format()),
          row('Total GST', Money(sale.totalTaxPaise).format()),
          pw.Divider(),
          row('GRAND TOTAL', Money(sale.grandTotalPaise).format(), bold: true),
          pw.Divider(),
          for (final p in r.payments)
            row(
              '${paymentMethodLabel(p.method)}${p.reference != null ? ' (${p.reference})' : ''} (manual)',
              Money(p.amountPaise).format(),
            ),
          if (r.changeDuePaise > 0)
            row('Change due', Money(r.changeDuePaise).format()),
          pw.SizedBox(height: 8),
          pw.Text(
            'UPI/card recorded on manual cashier confirmation. '
            'No bank/gateway verification claimed.',
            style: const pw.TextStyle(fontSize: 8),
          ),
          pw.SizedBox(height: 4),
          pw.Center(
            child: pw.Text(
              'Thank you',
              style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            ),
          ),
          pw.Center(
            child: pw.Text(
              'Powered by Roventis Retail',
              style: const pw.TextStyle(fontSize: 8),
            ),
          ),
        ],
      ),
    ),
  );
  return doc.save();
}

class ReceiptPrintButtons extends StatelessWidget {
  final ReceiptModel receipt;
  const ReceiptPrintButtons({super.key, required this.receipt});
  @override
  Widget build(BuildContext context) {
    final name = receipt.sale.invoiceNumber.replaceAll('/', '-');
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton.icon(
          icon: const Icon(Icons.print_outlined),
          label: const Text('Print receipt (80mm)'),
          onPressed: () => Printing.layoutPdf(
            name: '$name-receipt',
            onLayout: (_) => buildReceiptPdf(receipt),
          ),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.picture_as_pdf_outlined),
          label: const Text('A4 invoice PDF'),
          onPressed: () async {
            final bytes = await buildReceiptPdf(receipt, a4: true);
            await Printing.sharePdf(
              bytes: bytes,
              filename: '$name-invoice.pdf',
            );
          },
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.share_outlined),
          label: const Text('Share receipt PDF'),
          onPressed: () async {
            final bytes = await buildReceiptPdf(receipt);
            await Printing.sharePdf(
              bytes: bytes,
              filename: '$name-receipt.pdf',
            );
          },
        ),
      ],
    );
  }
}
