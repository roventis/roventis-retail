import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../../app/providers.dart';
import '../../app/theme/tokens.dart';
import '../../core/money/money.dart';
import '../../shared/widgets/app_widgets.dart';
import 'report_service.dart';

/// Reports — clean big-company pattern (Zoho/Shopify style):
/// range chips, KPI row, sales chart, then GST / top products /
/// inventory tables, CSV + PDF export. All figures from persisted
/// sales snapshots; UPI/card are manual-confirmation totals.
class ReportsPage extends ConsumerStatefulWidget {
  const ReportsPage({super.key});
  @override
  ConsumerState<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends ConsumerState<ReportsPage> {
  int _days = 7; // 1 today, 7, 30, 3650 all
  Future<ReportData>? _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    final now = DateTime.now();
    final end = DateTime(now.year, now.month, now.day + 1);
    final start = _days >= 3650
        ? DateTime(2000)
        : DateTime(now.year, now.month, now.day - (_days - 1));
    _future = ReportService(ref.read(databaseProvider)).load(start, end);
  }

  Future<void> _exportCsv(ReportData r) async {
    final bytes = Uint8List.fromList(utf8.encode(reportCsv(r)));
    final path = await FilePicker.platform.saveFile(
      dialogTitle: 'Save report CSV',
      fileName: 'roventis-report.csv',
      bytes: bytes,
    );
    if (mounted && path != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Report CSV saved')));
    }
  }

  Future<void> _exportPdf(ReportData r) async {
    final fontData = await rootBundle.load('assets/fonts/Inter-Variable.ttf');
    final inter = pw.Font.ttf(fontData);
    final doc = pw.Document(
      theme: pw.ThemeData.withFont(base: inter, bold: inter),
    );
    String m(int p) => Money(p).format();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        build: (ctx) => [
          pw.Text(
            'Roventis Retail — Report',
            style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
          ),
          pw.Text(
            '${DateFormat('dd MMM yyyy').format(r.from)} to ${DateFormat('dd MMM yyyy').format(r.to.subtract(const Duration(days: 1)))}',
          ),
          pw.SizedBox(height: 12),
          pw.TableHelper.fromTextArray(
            data: [
              ['Metric', 'Value'],
              ['Sales', '${r.saleCount}'],
              ['Grand total', m(r.grandTotalPaise)],
              ['Taxable', m(r.taxablePaise)],
              [
                'CGST / SGST / IGST',
                '${m(r.cgstPaise)} / ${m(r.sgstPaise)} / ${m(r.igstPaise)}',
              ],
              ['Discounts', m(r.discountPaise)],
              [
                'Cash / UPI (manual) / Card (manual)',
                '${m(r.cashPaise)} / ${m(r.upiPaise)} / ${m(r.cardPaise)}',
              ],
              ['Inventory value (cost)', m(r.inventoryValuePaise)],
              ['Low stock items', '${r.lowStockCount}'],
            ],
          ),
          pw.SizedBox(height: 16),
          pw.Text(
            'GST by rate',
            style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
          ),
          pw.TableHelper.fromTextArray(
            data: [
              ['Rate', 'Taxable', 'Tax'],
              for (final g in r.gstByRate)
                ['${g.rateBps / 100}%', m(g.taxablePaise), m(g.taxPaise)],
            ],
          ),
          pw.SizedBox(height: 16),
          pw.Text(
            'Top products',
            style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
          ),
          pw.TableHelper.fromTextArray(
            data: [
              ['Product', 'SKU', 'Qty', 'Revenue'],
              for (final p in r.topProducts)
                [p.name, p.sku, '${p.qtyMilli ~/ 1000}', m(p.revenuePaise)],
            ],
          ),
          pw.SizedBox(height: 16),
          pw.Text(
            'Inventory (lowest stock first)',
            style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
          ),
          pw.TableHelper.fromTextArray(
            data: [
              ['Product', 'SKU', 'Stock', 'Reorder', 'Value'],
              for (final i in r.inventory.take(50))
                [
                  i.name,
                  i.sku,
                  '${i.stockMilli ~/ 1000}',
                  '${i.reorder}',
                  m(i.valuePaise),
                ],
            ],
          ),
        ],
      ),
    );
    await Printing.sharePdf(
      bytes: await doc.save(),
      filename: 'roventis-report.pdf',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Reports')),
      body: FutureBuilder<ReportData>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const LoadingState(message: 'Loading reports…');
          }
          if (snap.hasError) {
            return ErrorState(
              message: 'Could not load reports.',
              onRetry: () => setState(_reload),
            );
          }
          final r = snap.data!;
          final maxDay = r.byDay.fold<int>(
            1,
            (a, d) => d.totalPaise > a ? d.totalPaise : a,
          );
          return SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1200),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final (label, days) in [
                          ('Today', 1),
                          ('7 days', 7),
                          ('30 days', 30),
                          ('All time', 3650),
                        ])
                          ChoiceChip(
                            label: Text(label),
                            selected: _days == days,
                            onSelected: (_) => setState(() {
                              _days = days;
                              _reload();
                            }),
                          ),
                        const SizedBox(width: 16),
                        OutlinedButton.icon(
                          onPressed: () => _exportCsv(r),
                          icon: const Icon(Icons.table_view_outlined),
                          label: const Text('Export CSV'),
                        ),
                        FilledButton.icon(
                          onPressed: () => _exportPdf(r),
                          icon: const Icon(Icons.picture_as_pdf_outlined),
                          label: const Text('Export PDF'),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xl),
                    Wrap(
                      spacing: 16,
                      runSpacing: 16,
                      children: [
                        _kpi(
                          'Total sales',
                          Money(r.grandTotalPaise).format(),
                          '${r.saleCount} bills · avg ${Money(r.avgBillPaise).format()}',
                        ),
                        _kpi(
                          'GST collected',
                          Money(r.totalTaxPaise).format(),
                          'CGST ${Money(r.cgstPaise).format()} · SGST ${Money(r.sgstPaise).format()} · IGST ${Money(r.igstPaise).format()}',
                        ),
                        _kpi(
                          'Payments',
                          Money(
                            r.cashPaise + r.upiPaise + r.cardPaise,
                          ).format(),
                          'Cash ${Money(r.cashPaise).format()} · UPI ${Money(r.upiPaise).format()} · Card ${Money(r.cardPaise).format()} (manual)',
                        ),
                        _kpi(
                          'Inventory value',
                          Money(r.inventoryValuePaise).format(),
                          '${r.lowStockCount} low-stock items',
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sectionGap),
                    const Text('Sales by day', style: AppText.h2),
                    const SizedBox(height: AppSpacing.md),
                    if (r.byDay.isEmpty)
                      const Text(
                        'No sales in this period yet.',
                        style: AppText.bodySmall,
                      )
                    else
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.lg),
                          child: Column(
                            children: [
                              for (final d in r.byDay)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 4,
                                  ),
                                  child: Row(
                                    children: [
                                      SizedBox(
                                        width: 96,
                                        child: Text(
                                          d.day,
                                          style: AppText.bodySmall,
                                        ),
                                      ),
                                      Expanded(
                                        child: LinearProgressIndicator(
                                          value: d.totalPaise / maxDay,
                                          minHeight: 14,
                                          borderRadius: BorderRadius.circular(
                                            7,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      SizedBox(
                                        width: 130,
                                        child: Text(
                                          '${Money(d.totalPaise).format()} (${d.count})',
                                          style: AppText.body,
                                          textAlign: TextAlign.right,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    const SizedBox(height: AppSpacing.sectionGap),
                    LayoutBuilder(
                      builder: (context, c) {
                        final tables = [
                          _table(
                            'GST by rate',
                            ['Rate', 'Taxable', 'Tax'],
                            [
                              for (final g in r.gstByRate)
                                [
                                  '${g.rateBps / 100}%',
                                  Money(g.taxablePaise).format(),
                                  Money(g.taxPaise).format(),
                                ],
                            ],
                          ),
                          _table(
                            'Top products',
                            ['Product', 'Qty', 'Revenue'],
                            [
                              for (final p in r.topProducts)
                                [
                                  p.name,
                                  '${p.qtyMilli ~/ 1000}',
                                  Money(p.revenuePaise).format(),
                                ],
                            ],
                          ),
                        ];
                        return c.maxWidth > 800
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: tables[0]),
                                  const SizedBox(width: 16),
                                  Expanded(child: tables[1]),
                                ],
                              )
                            : Column(
                                children: [
                                  tables[0],
                                  const SizedBox(height: 16),
                                  tables[1],
                                ],
                              );
                      },
                    ),
                    const SizedBox(height: AppSpacing.sectionGap),
                    _table(
                      'Inventory — lowest stock first',
                      ['Product', 'SKU', 'Stock', 'Reorder', 'Value (cost)'],
                      [
                        for (final i in r.inventory.take(30))
                          [
                            i.name,
                            i.sku,
                            '${i.stockMilli ~/ 1000}',
                            '${i.reorder}',
                            Money(i.valuePaise).format(),
                          ],
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    const Text(
                      'UPI/card totals are manual cashier confirmations — no gateway verification is claimed.',
                      style: AppText.bodySmall,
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

  Widget _kpi(String label, String value, String sub) => SizedBox(
    width: 272,
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: AppText.bodySmall),
            const SizedBox(height: 4),
            Text(value, style: AppText.money),
            const SizedBox(height: 4),
            Text(sub, style: AppText.bodySmall),
          ],
        ),
      ),
    ),
  );

  Widget _table(String title, List<String> head, List<List<String>> rows) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: AppText.h2),
          const SizedBox(height: AppSpacing.md),
          Card(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columns: [for (final h in head) DataColumn(label: Text(h))],
                rows: [
                  for (final row in rows)
                    DataRow(
                      cells: [for (final cell in row) DataCell(Text(cell))],
                    ),
                ],
              ),
            ),
          ),
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('No data yet.', style: AppText.bodySmall),
            ),
        ],
      );
}
