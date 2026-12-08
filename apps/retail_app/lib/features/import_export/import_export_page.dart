import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:csv/csv.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme/tokens.dart';
import '../../core/catalog/validation.dart';
import '../../core/csv/csv_service.dart';
import '../../core/database/app_database.dart';
import '../../shared/widgets/app_widgets.dart';

/// Import / Export screen (Phase 2).
///
/// Import wizard: 1 file (pick or paste) → 2 column mapping → 3 validate
/// (dry-run + create-missing-taxonomy options) → 4 preview + full row-level
/// error list → 5 confirm + import (all-or-nothing) → report.
///
/// Export: pick an entity and a scope, build the CSV from the database and
/// save it through the platform save dialog. Formula-injection escaping is
/// documented on the page itself (see [_formulaNote]).
///
/// Money in CSV files is decimal rupees; parsing goes through
/// [parseMoneyToPaise] inside [CsvService]. Invalid rows are never silently
/// skipped and existing products are never auto-overwritten.
class ImportExportPage extends ConsumerStatefulWidget {
  const ImportExportPage({super.key});

  @override
  ConsumerState<ImportExportPage> createState() => _ImportExportPageState();
}

enum _ExportEntity { products, categories, brands, barcodes, taxProfiles, hsn }

enum _ExportScope { all, active, archived }

const _wizardStepLabels = ['File', 'Mapping', 'Validate', 'Preview', 'Import'];

class _ImportExportPageState extends ConsumerState<ImportExportPage> {
  final _csv = CsvService();
  final _pasteController = TextEditingController();

  // -- Wizard state -----------------------------------------------------------
  int _step = 0;
  String? _fileName;
  CsvParseResult? _parse;
  Map<String, String?> _mapping = {};
  bool _dryRun = false;
  bool _createMissing = false;
  List<RowValidation>? _validations;
  bool _validating = false;
  bool _importing = false;
  ImportReport? _report;
  String? _loadError;

  // -- Export state -----------------------------------------------------------
  _ExportEntity _exportEntity = _ExportEntity.products;
  _ExportScope _exportScope = _ExportScope.all;
  bool _exporting = false;
  String? _exportMessage;

  @override
  void dispose() {
    _pasteController.dispose();
    super.dispose();
  }

  // -- Wizard -----------------------------------------------------------------

  Future<void> _pickCsvFile() async {
    setState(() => _loadError = null);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['csv'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final file = result.files.single;
      String text;
      if (file.bytes != null) {
        text = utf8.decode(file.bytes!);
      } else if (file.path != null) {
        text = await File(file.path!).readAsString(encoding: utf8);
      } else {
        setState(() => _loadError = 'Could not read the selected file.');
        return;
      }
      _loadCsvText(text, file.name);
    } catch (e) {
      setState(() => _loadError = 'Could not open the file: $e');
    }
  }

  void _loadPastedCsv() {
    final text = _pasteController.text;
    if (text.trim().isEmpty) {
      setState(() => _loadError = 'Paste CSV text first, or pick a file.');
      return;
    }
    _loadCsvText(text, 'pasted CSV');
  }

  void _loadCsvText(String text, String sourceName) {
    final parsed = _csv.parse(text);
    setState(() {
      _loadError = null;
      _fileName = sourceName;
      _parse = parsed;
      _validations = null;
      _report = null;
      // Default mapping: each canonical header maps to itself when it is a
      // known import column, otherwise it is ignored.
      _mapping = {
        for (final h in parsed.headers)
          h: kImportColumns.contains(h) ? h : null,
      };
      _step = parsed.rows.isEmpty ? 0 : 1;
      if (parsed.rows.isEmpty && parsed.errors.isEmpty) {
        _loadError = 'The file contains no data rows.';
      }
    });
  }

  /// Rows with the user's column mapping applied. Unmapped headers are
  /// dropped; when two headers map to the same column the first wins.
  List<CsvRow> get _mappedRows {
    final parse = _parse;
    if (parse == null) return [];
    final mapped = <CsvRow>[];
    for (final row in parse.rows) {
      final values = <String, String>{};
      for (final header in parse.headers) {
        final target = _mapping[header];
        if (target != null) {
          values.putIfAbsent(target, () => row.values[header] ?? '');
        }
      }
      mapped.add(CsvRow(lineNumber: row.lineNumber, values: values));
    }
    return mapped;
  }

  Future<void> _runValidation() async {
    final rows = _mappedRows;
    if (rows.isEmpty) return;
    setState(() {
      _validating = true;
      _validations = null;
    });
    final db = ref.read(databaseProvider);
    final validations = await _csv.validateRows(
      db,
      rows,
      createMissingTaxonomy: _createMissing,
    );
    if (!mounted) return;
    setState(() {
      _validating = false;
      _validations = validations;
      _report = null;
      _step = 3;
    });
  }

  Future<void> _runImport() async {
    final rows = _mappedRows;
    final validations = _validations;
    if (rows.isEmpty || validations == null) return;
    if (validations.any((v) => !v.isValid)) return; // all-or-nothing
    setState(() => _importing = true);
    final db = ref.read(databaseProvider);
    final report = await _csv.importRows(
      db,
      rows,
      dryRun: _dryRun,
      createMissingTaxonomy: _createMissing,
    );
    if (!mounted) return;
    setState(() {
      _importing = false;
      _report = report;
    });
  }

  Future<void> _downloadTemplate() async {
    try {
      final bytes = Uint8List.fromList(utf8.encode(_csv.templateCsv()));
      final path = await FilePicker.platform.saveFile(
        dialogTitle: 'Save CSV template',
        fileName: 'roventis-retail-product-template.csv',
        type: FileType.custom,
        allowedExtensions: ['csv'],
        bytes: bytes,
      );
      if (!mounted) return;
      setState(
        () => _exportMessage = path == null
            ? 'Template download cancelled.'
            : 'Template saved to $path',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _exportMessage = 'Could not save the template: $e');
    }
  }

  void _resetWizard() {
    setState(() {
      _step = 0;
      _fileName = null;
      _parse = null;
      _mapping = {};
      _dryRun = false;
      _createMissing = false;
      _validations = null;
      _report = null;
      _loadError = null;
      _pasteController.clear();
    });
  }

  // -- Export -----------------------------------------------------------------

  static const _formulaNote =
      'Export safety — spreadsheet formula injection: any exported cell '
      'starting with =, +, - or @ (or a tab / carriage return) is prefixed '
      'with a single quote (\') so spreadsheet apps treat it as text and '
      'cannot execute it as a formula. The quote is part of the file, not '
      'part of your data.';

  String _toCsv(List<List<String>> table) {
    const writer = ListToCsvConverter();
    return writer.convert([
      for (final row in table)
        [for (final cell in row) CsvService.escapeCell(cell)],
    ]);
  }

  Future<void> _export() async {
    setState(() {
      _exporting = true;
      _exportMessage = null;
    });
    try {
      final db = ref.read(databaseProvider);
      final String csv;
      final String fileName;
      switch (_exportEntity) {
        case _ExportEntity.products:
          csv = await _exportProductsCsv(db);
          fileName = 'roventis-retail-products-${_exportScope.name}.csv';
        case _ExportEntity.categories:
          csv = await _exportCategoriesCsv(db);
          fileName = 'roventis-retail-categories.csv';
        case _ExportEntity.brands:
          csv = _toCsv([
            ['name', 'description', 'active'],
            for (final b in await db.getAllBrands())
              [b.name, b.description ?? '', b.isActive ? '1' : '0'],
          ]);
          fileName = 'roventis-retail-brands.csv';
        case _ExportEntity.barcodes:
          csv = await _exportBarcodesCsv(db);
          fileName = 'roventis-retail-barcodes.csv';
        case _ExportEntity.taxProfiles:
          csv = _toCsv([
            [
              'name',
              'rate_bps',
              'cgst_bps',
              'sgst_bps',
              'igst_bps',
              'inclusive',
              'effective_from',
              'effective_to',
              'active',
            ],
            for (final t in await db.getAllTaxProfiles())
              [
                t.name,
                t.rateBps.toString(),
                t.cgstBps.toString(),
                t.sgstBps.toString(),
                t.igstBps.toString(),
                t.isInclusive ? '1' : '0',
                t.effectiveFrom.toIso8601String(),
                t.effectiveTo?.toIso8601String() ?? '',
                t.isActive ? '1' : '0',
              ],
          ]);
          fileName = 'roventis-retail-tax-profiles.csv';
        case _ExportEntity.hsn:
          csv = _toCsv([
            ['code', 'type', 'description', 'notes', 'active'],
            for (final h in await db.getAllHsn())
              [
                h.code,
                h.type,
                h.description ?? '',
                h.notes ?? '',
                h.isActive ? '1' : '0',
              ],
          ]);
          fileName = 'roventis-retail-hsn.csv';
      }
      final path = await FilePicker.platform.saveFile(
        dialogTitle: 'Save export',
        fileName: fileName,
        type: FileType.custom,
        allowedExtensions: ['csv'],
        bytes: Uint8List.fromList(utf8.encode(csv)),
      );
      if (!mounted) return;
      setState(() {
        _exporting = false;
        _exportMessage = path == null
            ? 'Export cancelled — no file was written.'
            : 'Export saved to $path';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _exporting = false;
        _exportMessage = 'Export failed: $e';
      });
    }
  }

  Future<List<Product>> _allProductsForExport(AppDatabase db) async {
    final isActive = switch (_exportScope) {
      _ExportScope.all => null,
      _ExportScope.active => true,
      _ExportScope.archived => false,
    };
    final items = <Product>[];
    var offset = 0;
    const pageSize = 500;
    while (true) {
      final page = await db.queryProducts(
        isActive: isActive,
        limit: pageSize,
        offset: offset,
      );
      items.addAll(page.items);
      if (page.items.length < pageSize) break;
      offset += pageSize;
    }
    return items;
  }

  Future<String> _exportProductsCsv(AppDatabase db) async {
    final products = await _allProductsForExport(db);
    final categories = await db.getAllCategories();
    final brands = await db.getAllBrands();
    final taxes = await db.getAllTaxProfiles();
    final barcodes = await db.getAllBarcodes();
    final catById = {for (final c in categories) c.id: c.name};
    final brandById = {for (final b in brands) b.id: b.name};
    final taxById = {for (final t in taxes) t.id: t.name};
    final primaryBarcode = <String, String>{};
    for (final b in barcodes) {
      if (b.isActive &&
          b.isPrimary &&
          !primaryBarcode.containsKey(b.productId)) {
        primaryBarcode[b.productId] = b.barcode;
      }
    }
    final rows = <Map<String, String>>[
      for (final p in products)
        {
          'name': p.name,
          'sku': p.sku,
          'barcode': primaryBarcode[p.id] ?? '',
          'category': p.categoryId == null ? '' : (catById[p.categoryId] ?? ''),
          'brand': p.brandId == null
              ? (p.brand ?? '')
              : (brandById[p.brandId] ?? p.brand ?? ''),
          'description': p.description ?? '',
          'unit': p.unit,
          'purchase_cost': formatPaiseForInput(p.purchaseCostPaise),
          'selling_price': formatPaiseForInput(p.sellingPricePaise),
          'mrp': formatPaiseForInput(p.mrpPaise),
          'hsn': p.hsn ?? '',
          'gst_profile': p.taxProfileId == null
              ? ''
              : (taxById[p.taxProfileId] ?? ''),
          'active': p.isActive ? '1' : '0',
        },
    ];
    return _csv.exportProducts(rows);
  }

  Future<String> _exportCategoriesCsv(AppDatabase db) async {
    final categories = await db.getAllCategories();
    final byId = {for (final c in categories) c.id: c.name};
    return _toCsv([
      ['name', 'parent', 'description', 'icon', 'active'],
      for (final c in categories)
        [
          c.name,
          c.parentId == null ? '' : (byId[c.parentId] ?? ''),
          c.description ?? '',
          c.icon ?? '',
          c.isActive ? '1' : '0',
        ],
    ]);
  }

  Future<String> _exportBarcodesCsv(AppDatabase db) async {
    final barcodes = await db.getAllBarcodes();
    // Barcodes may belong to products outside the export scope, so resolve
    // names against the full product list.
    final all = await db.queryProducts(limit: 100000);
    final productById = {for (final p in all.items) p.id: p.name};
    return _toCsv([
      ['barcode', 'format', 'product', 'variant', 'primary', 'active'],
      for (final b in barcodes)
        [
          b.barcode,
          b.format,
          productById[b.productId] ?? b.productId,
          b.variantId ?? '',
          b.isPrimary ? '1' : '0',
          b.isActive ? '1' : '0',
        ],
    ]);
  }

  // -- Build ------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Import / Export')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.pagePaddingDesktop),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppBreakpoints.maxContentWidth,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildWizardCard(context),
                const SizedBox(height: AppSpacing.sectionGap),
                _buildExportCard(context),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWizardCard(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text('Import products (CSV)', style: AppText.h1),
                ),
                AppButton(
                  key: const Key('download-template'),
                  label: 'Download template',
                  onPressed: _downloadTemplate,
                  kind: AppButtonKind.secondary,
                  icon: Icons.download_outlined,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            const Text(
              'All-or-nothing import: every row is validated first. If any '
              'row is invalid, nothing is written and every error is listed '
              'below — invalid rows are never silently skipped and existing '
              'products are never overwritten.',
              style: AppText.bodySmall,
            ),
            const SizedBox(height: AppSpacing.lg),
            _StepIndicator(currentStep: _step, report: _report),
            const SizedBox(height: AppSpacing.lg),
            _buildStepContent(context),
            if (_step > 0 || _report != null) ...[
              const SizedBox(height: AppSpacing.lg),
              Align(
                alignment: Alignment.centerRight,
                child: AppButton(
                  key: const Key('start-over-button'),
                  label: 'Start over',
                  onPressed: _resetWizard,
                  kind: AppButtonKind.secondary,
                  icon: Icons.refresh_outlined,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStepContent(BuildContext context) {
    return switch (_step) {
      0 => _buildFileStep(context),
      1 => _buildMappingStep(context),
      2 => _buildValidateStep(context),
      3 => _buildPreviewStep(context),
      _ => _buildImportStep(context),
    };
  }

  Widget _buildFileStep(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            AppButton(
              key: const Key('pick-csv-file'),
              label: 'Choose CSV file',
              onPressed: _pickCsvFile,
              icon: Icons.file_upload_outlined,
            ),
            const SizedBox(width: AppSpacing.md),
            const Expanded(
              child: Text(
                'UTF-8 CSV with a header row. Expected columns: name, sku, '
                'barcode, category, brand, description, unit, purchase_cost, '
                'selling_price, mrp, hsn, gst_profile, active.',
                style: AppText.bodySmall,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        AppTextField(
          key: const Key('paste-field'),
          controller: _pasteController,
          label: 'Or paste CSV text',
          hint: 'name,sku,barcode,category,...',
          maxLines: 6,
        ),
        const SizedBox(height: AppSpacing.md),
        Align(
          alignment: Alignment.centerLeft,
          child: AppButton(
            key: const Key('load-pasted-csv'),
            label: 'Load pasted CSV',
            onPressed: _loadPastedCsv,
            kind: AppButtonKind.secondary,
            icon: Icons.paste_outlined,
          ),
        ),
        if (_loadError != null) ...[
          const SizedBox(height: AppSpacing.lg),
          _MessageBanner(message: _loadError!, isError: true),
        ],
        if (_parse != null && _parse!.errors.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.lg),
          _MessageBanner(message: _parse!.errors.join('\n'), isError: true),
        ],
      ],
    );
  }

  Widget _buildMappingStep(BuildContext context) {
    final parse = _parse;
    if (parse == null) {
      return const Text('No file loaded yet.', style: AppText.bodySmall);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'File: ${_fileName ?? 'unknown'} — ${parse.rows.length} data '
          'rows, ${parse.headers.length} columns. Map each file column to '
          'a product field, or ignore it.',
          style: AppText.bodySmall,
        ),
        if (parse.errors.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          _MessageBanner(message: parse.errors.join('\n'), isError: true),
        ],
        const SizedBox(height: AppSpacing.lg),
        for (final header in parse.headers) ...[
          Row(
            children: [
              Expanded(child: Text('“$header”', style: AppText.body)),
              const SizedBox(width: AppSpacing.md),
              SizedBox(
                width: 280,
                child: DropdownButtonFormField<String?>(
                  key: Key('mapping-$header'),
                  isExpanded: true,
                  initialValue: _mapping[header],
                  decoration: const InputDecoration(
                    labelText: 'Maps to',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('(ignore this column)'),
                    ),
                    for (final col in kImportColumns)
                      DropdownMenuItem<String?>(value: col, child: Text(col)),
                  ],
                  onChanged: (value) {
                    setState(() => _mapping[header] = value);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        const SizedBox(height: AppSpacing.md),
        _buildStepNav(
          onBack: () => setState(() => _step = 0),
          onNext: () => setState(() => _step = 2),
          nextLabel: 'Continue to validation',
        ),
      ],
    );
  }

  Widget _buildValidateStep(BuildContext context) {
    final rowCount = _mappedRows.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '$rowCount rows ready to validate. Validation checks names, SKUs, '
          'money amounts, units, HSN, tax profiles, categories, brands and '
          'barcodes — against the database and inside the file. Nothing is '
          'written during validation.',
          style: AppText.bodySmall,
        ),
        const SizedBox(height: AppSpacing.md),
        CheckboxListTile(
          key: const Key('dry-run-toggle'),
          title: const Text('Dry run — validate only, import nothing'),
          value: _dryRun,
          onChanged: (value) => setState(() => _dryRun = value ?? false),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
        ),
        CheckboxListTile(
          key: const Key('create-missing-toggle'),
          title: const Text(
            'Create missing categories and brands automatically',
          ),
          subtitle: const Text(
            'Off by default: unknown categories or brands are reported as '
            'errors instead.',
          ),
          value: _createMissing,
          onChanged: (value) => setState(() => _createMissing = value ?? false),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
        ),
        const SizedBox(height: AppSpacing.md),
        _buildStepNav(
          onBack: () => setState(() => _step = 1),
          onNext: _validating ? null : _runValidation,
          nextLabel: 'Validate rows',
          nextKey: const Key('validate-button'),
          isLoading: _validating,
        ),
      ],
    );
  }

  Widget _buildPreviewStep(BuildContext context) {
    final validations = _validations ?? [];
    final validCount = validations.where((v) => v.isValid).length;
    final invalid = validations.where((v) => !v.isValid).toList();
    final rows = _mappedRows;
    final previewRows = rows.take(10).toList();
    // Validation results line up 1:1 with rows, in order.
    final rowIsValid = [
      for (var i = 0; i < previewRows.length; i++)
        i < validations.length && validations[i].isValid,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            StatusChip(label: '${rows.length} rows', color: AppColors.info),
            StatusChip(label: '$validCount valid', color: AppColors.success),
            StatusChip(
              label: '${invalid.length} invalid',
              color: invalid.isEmpty ? AppColors.success : AppColors.danger,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        const Text('Preview (first 10 rows)', style: AppText.h2),
        const SizedBox(height: AppSpacing.sm),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            columns: const [
              DataColumn(label: Text('Row')),
              DataColumn(label: Text('Name')),
              DataColumn(label: Text('SKU')),
              DataColumn(label: Text('Category')),
              DataColumn(label: Text('Selling price')),
              DataColumn(label: Text('Status')),
            ],
            rows: [
              for (var i = 0; i < previewRows.length; i++)
                DataRow(
                  cells: [
                    DataCell(Text('${previewRows[i].lineNumber}')),
                    DataCell(
                      Text(
                        previewRows[i].get('name'),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    DataCell(Text(previewRows[i].get('sku'))),
                    DataCell(Text(previewRows[i].get('category'))),
                    DataCell(Text(previewRows[i].get('selling_price'))),
                    DataCell(
                      StatusChip(
                        label: rowIsValid[i] ? 'Valid' : 'Invalid',
                        color: rowIsValid[i]
                            ? AppColors.success
                            : AppColors.danger,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
        if (rows.length > 10)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Text(
              'Showing 10 of ${rows.length} rows.',
              style: AppText.bodySmall,
            ),
          ),
        const SizedBox(height: AppSpacing.lg),
        const Text('Row-level errors', style: AppText.h2),
        const SizedBox(height: AppSpacing.sm),
        if (invalid.isEmpty)
          const Text(
            'No errors — every row passed validation.',
            style: AppText.bodySmall,
          )
        else
          for (final v in invalid)
            Card(
              color: AppColors.danger.withValues(alpha: 0.06),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Row ${v.row.lineNumber}'
                      '${v.row.get('name').isEmpty ? '' : ' — ${v.row.get('name')}'}',
                      style: AppText.bodySmall.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    for (final error in v.errors)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.xs),
                        child: Text(
                          '• $error',
                          style: AppText.bodySmall.copyWith(
                            color: AppColors.danger,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
        const SizedBox(height: AppSpacing.lg),
        _buildStepNav(
          onBack: () => setState(() => _step = 2),
          onNext: () => setState(() => _step = 4),
          nextLabel: 'Continue to import',
        ),
      ],
    );
  }

  Widget _buildImportStep(BuildContext context) {
    final validations = _validations ?? [];
    final validCount = validations.where((v) => v.isValid).length;
    final invalidCount = validations.length - validCount;
    final report = _report;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (report == null) ...[
          Text(
            _dryRun
                ? 'Dry run: $validCount of ${validations.length} rows are '
                      'valid. Running the dry run validates and reports '
                      'without writing anything.'
                : 'Ready to import $validCount product(s). '
                      '${invalidCount > 0 ? '$invalidCount row(s) are invalid — '
                                'fix them or go back; the import will not run '
                                'until every row is valid.' : 'This writes every row in a single transaction.'}',
            style: AppText.bodySmall,
          ),
          const SizedBox(height: AppSpacing.lg),
          _buildStepNav(
            onBack: () => setState(() => _step = 3),
            onNext: invalidCount == 0 && !_importing ? _runImport : null,
            nextLabel: _dryRun ? 'Run dry-run' : 'Import $validCount products',
            nextKey: const Key('import-button'),
            isLoading: _importing,
          ),
        ] else ...[
          _buildReport(context, report),
        ],
      ],
    );
  }

  Widget _buildReport(BuildContext context, ImportReport report) {
    final failedRows = report.rowResults.where((v) => !v.isValid).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            StatusChip(
              label: '${report.totalRows} rows',
              color: AppColors.info,
            ),
            StatusChip(
              label: '${report.imported} imported',
              color: AppColors.success,
            ),
            StatusChip(
              label: '${report.failed} failed',
              color: report.failed == 0 ? AppColors.success : AppColors.danger,
            ),
            StatusChip(
              label: report.committed
                  ? (_dryRun ? 'Dry run — nothing written' : 'Committed')
                  : 'Not committed',
              color: report.committed ? AppColors.success : AppColors.warning,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          report.committed
              ? _dryRun
                    ? 'Dry run complete: ${report.imported} row(s) would import '
                          'cleanly. Nothing was written to the database.'
                    : 'Import complete: ${report.imported} product(s) imported '
                          'in a single transaction.'
              : 'Import did not commit. ${report.failed} row(s) failed '
                    'validation, so nothing was written.',
          style: AppText.bodySmall,
        ),
        if (failedRows.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.lg),
          const Text('Failed rows', style: AppText.h2),
          const SizedBox(height: AppSpacing.sm),
          for (final v in failedRows)
            Card(
              color: AppColors.danger.withValues(alpha: 0.06),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Row ${v.row.lineNumber}'
                      '${v.row.get('name').isEmpty ? '' : ' — ${v.row.get('name')}'}',
                      style: AppText.bodySmall.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    for (final error in v.errors)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.xs),
                        child: Text(
                          '• $error',
                          style: AppText.bodySmall.copyWith(
                            color: AppColors.danger,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildStepNav({
    required VoidCallback onBack,
    required VoidCallback? onNext,
    required String nextLabel,
    Key? nextKey,
    bool isLoading = false,
  }) {
    return Row(
      children: [
        AppButton(
          key: const Key('back-button'),
          label: 'Back',
          onPressed: onBack,
          kind: AppButtonKind.secondary,
          icon: Icons.arrow_back_outlined,
        ),
        const SizedBox(width: AppSpacing.md),
        AppButton(
          key: nextKey ?? const Key('continue-button'),
          label: nextLabel,
          onPressed: onNext,
          isLoading: isLoading,
        ),
      ],
    );
  }

  Widget _buildExportCard(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Export (CSV)', style: AppText.h1),
            const SizedBox(height: AppSpacing.sm),
            const Text(
              'Exports are built from the live database. Product exports '
              'use the same columns as the import template, so an exported '
              'file can be edited and imported again.',
              style: AppText.bodySmall,
            ),
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<_ExportEntity>(
                    key: const Key('export-entity-dropdown'),
                    isExpanded: true,
                    initialValue: _exportEntity,
                    decoration: const InputDecoration(
                      labelText: 'What to export',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: _ExportEntity.products,
                        child: Text('Products'),
                      ),
                      DropdownMenuItem(
                        value: _ExportEntity.categories,
                        child: Text('Categories'),
                      ),
                      DropdownMenuItem(
                        value: _ExportEntity.brands,
                        child: Text('Brands'),
                      ),
                      DropdownMenuItem(
                        value: _ExportEntity.barcodes,
                        child: Text('Barcodes'),
                      ),
                      DropdownMenuItem(
                        value: _ExportEntity.taxProfiles,
                        child: Text('Tax profiles'),
                      ),
                      DropdownMenuItem(
                        value: _ExportEntity.hsn,
                        child: Text('HSN classifications'),
                      ),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setState(() => _exportEntity = value);
                      }
                    },
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: DropdownButtonFormField<_ExportScope>(
                    key: const Key('export-scope-dropdown'),
                    isExpanded: true,
                    initialValue: _exportScope,
                    decoration: const InputDecoration(
                      labelText: 'Product scope',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: _ExportScope.all,
                        child: Text('All products'),
                      ),
                      DropdownMenuItem(
                        value: _ExportScope.active,
                        child: Text('Active products'),
                      ),
                      DropdownMenuItem(
                        value: _ExportScope.archived,
                        child: Text('Archived products'),
                      ),
                    ],
                    onChanged: _exportEntity == _ExportEntity.products
                        ? (value) {
                            if (value != null) {
                              setState(() => _exportScope = value);
                            }
                          }
                        : null,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Align(
              alignment: Alignment.centerLeft,
              child: AppButton(
                key: const Key('export-button'),
                label: 'Export CSV',
                onPressed: _exporting ? null : _export,
                icon: Icons.file_download_outlined,
                isLoading: _exporting,
              ),
            ),
            if (_exportMessage != null) ...[
              const SizedBox(height: AppSpacing.md),
              _MessageBanner(
                message: _exportMessage!,
                isError: _exportMessage!.startsWith('Export failed'),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            const _MessageBanner(message: _formulaNote, isError: false),
          ],
        ),
      ),
    );
  }
}

/// Numbered step indicator for the import wizard.
class _StepIndicator extends StatelessWidget {
  final int currentStep;
  final ImportReport? report;

  const _StepIndicator({required this.currentStep, required this.report});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < _wizardStepLabels.length; i++) ...[
          _StepDot(
            index: i,
            label: _wizardStepLabels[i],
            state: i < currentStep || (i == 4 && report != null)
                ? _StepState.done
                : i == currentStep
                ? _StepState.current
                : _StepState.upcoming,
          ),
          if (i < _wizardStepLabels.length - 1)
            const Expanded(child: Divider(height: 1)),
        ],
      ],
    );
  }
}

enum _StepState { upcoming, current, done }

class _StepDot extends StatelessWidget {
  final int index;
  final String label;
  final _StepState state;

  const _StepDot({
    required this.index,
    required this.label,
    required this.state,
  });

  @override
  Widget build(BuildContext context) {
    final Color bg;
    final Color fg;
    switch (state) {
      case _StepState.done:
        bg = AppColors.success;
        fg = Colors.white;
      case _StepState.current:
        bg = AppColors.accent;
        fg = Colors.white;
      case _StepState.upcoming:
        bg = AppColors.bgSecondary;
        fg = AppColors.textSecondary;
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 32,
          height: 32,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
          child: state == _StepState.done
              ? const Icon(Icons.check, size: 18, color: Colors.white)
              : Text(
                  '${index + 1}',
                  style: AppText.bodySmall.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w600,
                  ),
                ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(label, style: AppText.caption.copyWith(color: fg)),
      ],
    );
  }
}

/// Inline information / error banner. Errors are shown here in full —
/// never hidden behind a toast.
class _MessageBanner extends StatelessWidget {
  final String message;
  final bool isError;

  const _MessageBanner({required this.message, required this.isError});

  @override
  Widget build(BuildContext context) {
    final color = isError ? AppColors.danger : AppColors.info;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isError ? Icons.error_outline : Icons.info_outline,
            size: 20,
            color: color,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: Text(message, style: AppText.bodySmall)),
        ],
      ),
    );
  }
}
