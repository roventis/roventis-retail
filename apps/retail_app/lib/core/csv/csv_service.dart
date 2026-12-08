import 'package:csv/csv.dart';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../barcode/barcode.dart';
import '../catalog/sku.dart';
import '../catalog/validation.dart';
import '../database/app_database.dart';
import '../../features/catalog/catalog_service.dart';

/// Canonical import columns. Headers are matched case-insensitively after
/// trimming and collapsing spaces to underscores; the aliases below cover
/// common spellings from spreadsheet exports.
const List<String> kImportColumns = [
  'name',
  'sku',
  'barcode',
  'category',
  'brand',
  'description',
  'unit',
  'purchase_cost',
  'selling_price',
  'mrp',
  'hsn',
  'gst_profile',
  'active',
];

const Map<String, String> kColumnAliases = {
  'product_name': 'name',
  'product': 'name',
  'purchase cost': 'purchase_cost',
  'purchasecost': 'purchase_cost',
  'cost': 'purchase_cost',
  'selling price': 'selling_price',
  'sellingprice': 'selling_price',
  'price': 'selling_price',
  'gst': 'gst_profile',
  'tax_profile': 'gst_profile',
  'tax profile': 'gst_profile',
  'status': 'active',
};

/// One parsed row, with its original line number (1-based, header = 1).
class CsvRow {
  final int lineNumber;
  final Map<String, String> values;

  const CsvRow({required this.lineNumber, required this.values});

  String get(String column) => (values[column] ?? '').trim();
}

/// Result of parsing raw CSV text.
class CsvParseResult {
  final List<String> headers;
  final List<CsvRow> rows;
  final List<String> errors;

  const CsvParseResult({
    required this.headers,
    required this.rows,
    required this.errors,
  });

  bool get hasErrors => errors.isNotEmpty;
}

/// One row's validation outcome.
class RowValidation {
  final CsvRow row;
  final List<String> errors;

  const RowValidation({required this.row, required this.errors});

  bool get isValid => errors.isEmpty;
}

/// Import outcome. All-or-nothing: either every valid row is committed or
/// nothing is (a single transaction). [committed] is false for dry runs
/// and for failed imports.
class ImportReport {
  final int totalRows;
  final int imported;
  final int failed;
  final bool committed;
  final List<RowValidation> rowResults;

  const ImportReport({
    required this.totalRows,
    required this.imported,
    required this.failed,
    required this.committed,
    required this.rowResults,
  });
}

/// CSV parsing, validation, import and export for the product catalog.
///
/// Parsing uses the maintained `csv` package (RFC 4180: quoted fields,
/// embedded commas, embedded newlines, escaped quotes) — never a manual
/// split on commas. Encoding: UTF-8 with optional BOM.
class CsvService {
  static const _converter = CsvToListConverter(
    eol: '\n',
    shouldParseNumbers: false,
  );
  static const _writer = ListToCsvConverter();

  /// Parses CSV text into headers + rows. Header names are normalized;
  /// unknown headers are kept and reported as errors (they are ignored
  /// for import, but the user is told).
  CsvParseResult parse(String content) {
    var text = content;
    if (text.startsWith('\uFEFF')) text = text.substring(1); // strip BOM
    text = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    if (text.trim().isEmpty) {
      return const CsvParseResult(
        headers: [],
        rows: [],
        errors: ['The file is empty.'],
      );
    }
    List<List<dynamic>> table;
    try {
      table = _converter.convert(text);
    } catch (e) {
      return CsvParseResult(
        headers: [],
        rows: [],
        errors: ['Could not parse the CSV file: $e'],
      );
    }
    if (table.isEmpty) {
      return const CsvParseResult(
        headers: [],
        rows: [],
        errors: ['The file has no header row.'],
      );
    }
    final rawHeaders = table.first.map((c) => c.toString()).toList();
    final headers = rawHeaders.map(_canonicalHeader).toList();
    final errors = <String>[];
    final unknown = <String>[];
    for (var i = 0; i < rawHeaders.length; i++) {
      if (!kImportColumns.contains(headers[i])) {
        unknown.add(rawHeaders[i]);
      }
    }
    if (unknown.isNotEmpty) {
      errors.add('Unknown columns (ignored): ${unknown.join(', ')}.');
    }
    if (!headers.contains('name')) {
      errors.add('Missing required column: name.');
    }
    if (!headers.contains('sku')) {
      errors.add('Missing required column: sku.');
    }
    final rows = <CsvRow>[];
    for (var i = 1; i < table.length; i++) {
      final cells = table[i];
      if (cells.every((c) => c.toString().trim().isEmpty)) {
        continue; // skip blank lines
      }
      final values = <String, String>{};
      for (var j = 0; j < headers.length && j < cells.length; j++) {
        values[headers[j]] = cells[j].toString();
      }
      rows.add(CsvRow(lineNumber: i + 1, values: values));
    }
    return CsvParseResult(headers: headers, rows: rows, errors: errors);
  }

  static String _canonicalHeader(String raw) {
    final cleaned = raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '_');
    return kColumnAliases[cleaned] ?? cleaned;
  }

  /// Validates parsed rows against the database without writing anything.
  /// Checks: required fields, money format, units, HSN, tax profile,
  /// category/brand existence (or marks them for creation when
  /// [createMissingTaxonomy] is true), duplicate SKUs and barcodes
  /// (inside the file and against the database).
  Future<List<RowValidation>> validateRows(
    AppDatabase db,
    List<CsvRow> rows, {
    bool createMissingTaxonomy = false,
  }) async {
    final results = <RowValidation>[];
    final seenSkus = <String>{};
    final seenBarcodes = <String>{};
    final categories = await db.getAllCategories();
    final brands = await db.getAllBrands();
    final taxes = await db.getAllTaxProfiles();
    final catByName = {
      for (final c in categories) c.name.trim().toLowerCase(): c,
    };
    final brandByName = {
      for (final b in brands) b.name.trim().toLowerCase(): b,
    };
    final taxByName = {for (final t in taxes) t.name.trim().toLowerCase(): t};
    final store = await db.getStore();

    for (final row in rows) {
      final errors = <String>[];
      final name = row.get('name');
      final sku = row.get('sku');
      if (name.isEmpty) errors.add('Name is required.');
      if (sku.isEmpty) {
        errors.add('SKU is required.');
      } else {
        final skuError = _validateSkuSimple(sku);
        if (skuError != null) errors.add(skuError);
        final normalized = sku.trim().toUpperCase().replaceAll(
          RegExp(r'\s+'),
          '-',
        );
        if (!seenSkus.add(normalized)) {
          errors.add('SKU "$sku" appears twice in this file.');
        } else if (store != null &&
            !await db.isSkuAvailable(store.id, normalized)) {
          errors.add('SKU "$sku" already exists in the catalog.');
        }
      }
      final purchase = _parseMoneyCell(row.get('purchase_cost'));
      final selling = _parseMoneyCell(row.get('selling_price'));
      final mrp = _parseMoneyCell(row.get('mrp'));
      if (row.get('purchase_cost').isNotEmpty && purchase == null) {
        errors.add(
          'Purchase cost "${row.get('purchase_cost')}" is not a valid amount.',
        );
      }
      if (row.get('selling_price').isNotEmpty && selling == null) {
        errors.add(
          'Selling price "${row.get('selling_price')}" is not a valid amount.',
        );
      }
      if (row.get('mrp').isNotEmpty && mrp == null) {
        errors.add('MRP "${row.get('mrp')}" is not a valid amount.');
      }
      if (purchase != null && purchase < 0) {
        errors.add('Purchase cost cannot be negative.');
      }
      if (selling != null && selling < 0) {
        errors.add('Selling price cannot be negative.');
      }
      if (mrp != null && mrp < 0) errors.add('MRP cannot be negative.');
      if (mrp != null && selling != null && mrp > 0 && selling > mrp) {
        errors.add('Selling price cannot exceed MRP.');
      }
      final unit = row.get('unit');
      if (unit.isNotEmpty && !_isKnownUnit(unit)) {
        errors.add('Unit "$unit" is not supported.');
      }
      final hsn = row.get('hsn');
      if (hsn.isNotEmpty) {
        final hsnError = validateHsn(hsn);
        if (hsnError != null) errors.add('HSN: $hsnError');
      }
      final category = row.get('category');
      if (category.isNotEmpty &&
          !catByName.containsKey(category.toLowerCase())) {
        if (createMissingTaxonomy) {
          // Will be created during import; no error.
        } else {
          errors.add('Category "$category" does not exist.');
        }
      }
      final brand = row.get('brand');
      if (brand.isNotEmpty && !brandByName.containsKey(brand.toLowerCase())) {
        if (!createMissingTaxonomy) {
          errors.add('Brand "$brand" does not exist.');
        }
      }
      final tax = row.get('gst_profile');
      if (tax.isNotEmpty && !taxByName.containsKey(tax.toLowerCase())) {
        errors.add('Tax profile "$tax" does not exist.');
      }
      final barcode = row.get('barcode');
      if (barcode.isNotEmpty) {
        final barcodeError = validateBarcode(barcode);
        if (barcodeError != null) {
          errors.add('Barcode: $barcodeError');
        } else {
          final normalized = normalizeBarcode(barcode);
          if (!seenBarcodes.add(normalized)) {
            errors.add('Barcode "$barcode" appears twice in this file.');
          } else {
            final clash =
                await (db.select(db.productBarcodes)..where(
                      (b) =>
                          b.normalized.equals(normalized) &
                          b.isActive.equals(true),
                    ))
                    .getSingleOrNull();
            if (clash != null) {
              errors.add('Barcode "$barcode" is already registered.');
            }
          }
        }
      }
      final active = row.get('active');
      if (active.isNotEmpty &&
          !{
            '1',
            '0',
            'true',
            'false',
            'yes',
            'no',
          }.contains(active.toLowerCase())) {
        errors.add('Active must be 1/0, true/false or yes/no.');
      }
      results.add(RowValidation(row: row, errors: errors));
    }
    return results;
  }

  /// Validates, then commits every valid row in ONE transaction.
  /// If any row is invalid, nothing is written and the report lists the
  /// errors. [dryRun] validates only. Returns the import report.
  Future<ImportReport> importRows(
    AppDatabase db,
    List<CsvRow> rows, {
    bool dryRun = false,
    bool createMissingTaxonomy = false,
  }) async {
    if (rows.isEmpty) {
      return const ImportReport(
        totalRows: 0,
        imported: 0,
        failed: 0,
        committed: false,
        rowResults: [],
      );
    }
    final validations = await validateRows(
      db,
      rows,
      createMissingTaxonomy: createMissingTaxonomy,
    );
    final invalid = validations.where((v) => !v.isValid).length;
    if (invalid > 0 || dryRun) {
      return ImportReport(
        totalRows: rows.length,
        imported: 0,
        failed: invalid,
        committed: false,
        rowResults: validations,
      );
    }
    final service = CatalogService(db);
    final categories = await db.getAllCategories();
    final brands = await db.getAllBrands();
    final taxes = await db.getAllTaxProfiles();
    final catByName = {
      for (final c in categories) c.name.trim().toLowerCase(): c,
    };
    final brandByName = {
      for (final b in brands) b.name.trim().toLowerCase(): b,
    };
    final taxByName = {for (final t in taxes) t.name.trim().toLowerCase(): t};
    var imported = 0;
    try {
      await db.transaction(() async {
        for (final validation in validations) {
          final row = validation.row;
          String? categoryId;
          final categoryName = row.get('category');
          if (categoryName.isNotEmpty) {
            final existing = catByName[categoryName.toLowerCase()];
            if (existing != null) {
              categoryId = existing.id;
            } else if (createMissingTaxonomy) {
              categoryId = await _createCategoryInline(db, categoryName);
              final created = await (db.select(
                db.categories,
              )..where((c) => c.id.equals(categoryId!))).getSingle();
              catByName[categoryName.toLowerCase()] = created;
            }
          }
          String? brandId;
          final brandName = row.get('brand');
          if (brandName.isNotEmpty) {
            final existing = brandByName[brandName.toLowerCase()];
            if (existing != null) {
              brandId = existing.id;
            } else if (createMissingTaxonomy) {
              brandId = await _createBrandInline(db, brandName);
              final created = await (db.select(
                db.brands,
              )..where((b) => b.id.equals(brandId!))).getSingle();
              brandByName[brandName.toLowerCase()] = created;
            }
          }
          String? taxId;
          final taxName = row.get('gst_profile');
          if (taxName.isNotEmpty) {
            taxId = taxByName[taxName.toLowerCase()]?.id;
          }
          final activeRaw = row.get('active').toLowerCase();
          final active =
              activeRaw.isEmpty || {'1', 'true', 'yes'}.contains(activeRaw);
          await service.createProduct(
            ProductInput(
              name: row.get('name'),
              description: row.get('description'),
              sku: row.get('sku'),
              brandId: brandId,
              categoryId: categoryId,
              unit: row.get('unit').isEmpty ? 'pcs' : row.get('unit'),
              purchaseCostPaise: _parseMoneyCell(row.get('purchase_cost')) ?? 0,
              sellingPricePaise: _parseMoneyCell(row.get('selling_price')) ?? 0,
              mrpPaise: _parseMoneyCell(row.get('mrp')) ?? 0,
              taxProfileId: taxId,
              hsn: row.get('hsn').isEmpty ? null : row.get('hsn'),
              barcodes: row.get('barcode').isEmpty ? [] : [row.get('barcode')],
            ),
          );
          imported++;
          if (!active) {
            // createProduct always creates active products; archive when
            // the row asked for inactive.
            final created = await (db.select(
              db.products,
            )..where((p) => p.sku.equals(row.get('sku').trim()))).getSingle();
            await service.archiveProduct(created.id);
          }
        }
        await db.recordAudit(
          action: 'bulk_import_completed',
          entityType: 'product',
          detailsJson: '{"imported": $imported, "total": ${rows.length}}',
        );
      });
    } on CatalogException catch (e) {
      // A mid-import failure rolls the whole transaction back; report it
      // as a single failure on the first row so the user sees the cause.
      return ImportReport(
        totalRows: rows.length,
        imported: 0,
        failed: rows.length,
        committed: false,
        rowResults: [
          RowValidation(
            row: rows.first,
            errors: ['Import failed and was rolled back: ${e.message}'],
          ),
          ...validations.skip(1),
        ],
      );
    }
    return ImportReport(
      totalRows: rows.length,
      imported: imported,
      failed: 0,
      committed: true,
      rowResults: validations,
    );
  }

  Future<String> _createCategoryInline(AppDatabase db, String name) async {
    final store = await db.getStore();
    if (store == null) throw const CatalogException('No store is set up yet.');
    final id = const Uuid().v4();
    await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            id: id,
            storeId: store.id,
            name: name.trim(),
          ),
        );
    return id;
  }

  Future<String> _createBrandInline(AppDatabase db, String name) async {
    final store = await db.getStore();
    if (store == null) throw const CatalogException('No store is set up yet.');
    final id = const Uuid().v4();
    await db
        .into(db.brands)
        .insert(
          BrandsCompanion.insert(
            id: id,
            storeId: store.id,
            name: name.trim(),
            normalizedName: name
                .trim()
                .replaceAll(RegExp(r'\s+'), ' ')
                .toLowerCase(),
            createdAt: DateTime.now().toUtc(),
          ),
        );
    return id;
  }

  // -- Export ---------------------------------------------------------------

  /// Serializes product rows for export. Money is written as decimal
  /// rupees with two places. Cells are escaped against spreadsheet
  /// formula injection (leading =, +, -, @, tab, CR get a leading `'`),
  /// per OWASP guidance.
  String exportProducts(List<Map<String, String>> rows) {
    final table = <List<String>>[
      [
        'name',
        'sku',
        'barcode',
        'category',
        'brand',
        'description',
        'unit',
        'purchase_cost',
        'selling_price',
        'mrp',
        'hsn',
        'gst_profile',
        'active',
      ],
      for (final row in rows)
        [
          for (final col in [
            'name',
            'sku',
            'barcode',
            'category',
            'brand',
            'description',
            'unit',
            'purchase_cost',
            'selling_price',
            'mrp',
            'hsn',
            'gst_profile',
            'active',
          ])
            escapeCell(row[col] ?? ''),
        ],
    ];
    return _writer.convert(table);
  }

  /// Prefixes a cell with `'` when it could be interpreted as a formula
  /// by spreadsheet software.
  static String escapeCell(String value) {
    if (value.isEmpty) return value;
    final first = value[0];
    if (first == '=' ||
        first == '+' ||
        first == '-' ||
        first == '@' ||
        first == '\t' ||
        first == '\r') {
      return "'$value";
    }
    return value;
  }

  /// Downloadable example template for the import wizard.
  String templateCsv() {
    return _writer.convert([
      [
        'name',
        'sku',
        'barcode',
        'category',
        'brand',
        'description',
        'unit',
        'purchase_cost',
        'selling_price',
        'mrp',
        'hsn',
        'gst_profile',
        'active',
      ],
      [
        'Tata Salt 1 kg',
        'TATA-SALT-1KG',
        '8901030895008',
        'Grocery',
        'Tata',
        'Iodised salt, 1 kg pack',
        'pcs',
        '24.00',
        '28.00',
        '28.00',
        '2501',
        'GST 5%',
        '1',
      ],
      [
        'Example, with comma',
        'EX-001',
        '',
        'Grocery',
        '',
        'Description "quoted" and, with commas',
        'pcs',
        '10.50',
        '12.00',
        '15.00',
        '1905',
        'GST 5%',
        '1',
      ],
    ]);
  }

  // -- Small local helpers (kept here so the CSV layer stays independent) --

  static int? _parseMoneyCell(String raw) {
    if (raw.trim().isEmpty) return null;
    return parseMoneyToPaise(raw);
  }

  static String? _validateSkuSimple(String sku) => validateSku(sku);

  static bool _isKnownUnit(String unit) {
    return kUnits.contains(unit.trim().toLowerCase());
  }
}
