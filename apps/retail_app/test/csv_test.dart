import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roventis_retail/core/csv/csv_service.dart';
import 'package:roventis_retail/core/database/app_database.dart';

import 'test_setup.dart';

/// Service-level CSV tests (no widgets): parse, validate, import
/// (all-or-nothing), dry-run, rollback, export escaping and the template.
/// Runs against a seeded in-memory database — never the real app database.
void main() {
  ensureSqlite3ForTests();

  late AppDatabase db;
  final csv = CsvService();

  setUp(() async {
    db = AppDatabase.memory();
    await db.seedIfEmpty();
  });

  tearDown(() async => db.close());

  Future<int> productCount() => db.countProducts();

  const header =
      'name,sku,barcode,category,brand,description,unit,purchase_cost,'
      'selling_price,mrp,hsn,gst_profile,active';

  List<CsvRow> rowsOf(String text) {
    final parsed = csv.parse(text);
    expect(parsed.errors, isEmpty, reason: 'CSV should parse cleanly');
    return parsed.rows;
  }

  String twoValidRows() =>
      '$header\n'
      'CSV Widget One,CSV-WIDGET-001,RRT-CSV-001,Grocery,Tata,First test product,pcs,10.00,12.00,15.00,2501,GST 5%,1\n'
      'CSV Widget Two,CSV-WIDGET-002,RRT-CSV-002,Grocery,Tata,Second test product,pcs,20.00,25.00,30.00,2501,GST 5%,1';

  group('CsvService import', () {
    test('valid import commits 2 rows', () async {
      final before = await productCount();
      final rows = rowsOf(twoValidRows());
      final report = await csv.importRows(db, rows);
      expect(report.committed, isTrue);
      expect(report.imported, 2);
      expect(report.failed, 0);
      expect(await productCount(), before + 2);
      final found = await db.queryProducts(query: 'CSV-WIDGET-001');
      expect(found.items, hasLength(1));
      expect(found.items.first.name, 'CSV Widget One');
      expect(found.items.first.sellingPricePaise, 1200);
    });

    test('invalid import (bad price + duplicate SKU) commits nothing', () async {
      final before = await productCount();
      final rows = rowsOf(
        '$header\n'
        'Bad Price Row,CSV-BAD-001,RRT-CSV-BAD1,Grocery,Tata,,pcs,not-a-price,12.00,15.00,2501,GST 5%,1\n'
        'Duplicate Sku Row,TATA-SALT-1KG,RRT-CSV-BAD2,Grocery,Tata,,pcs,10.00,12.00,15.00,2501,GST 5%,1',
      );
      final report = await csv.importRows(db, rows);
      expect(report.committed, isFalse);
      expect(report.imported, 0);
      expect(report.failed, 2);
      expect(await productCount(), before);
      // The row-level errors name the actual problems.
      final allErrors = report.rowResults.expand((v) => v.errors).toList();
      expect(allErrors.any((e) => e.contains('not-a-price')), isTrue);
      expect(allErrors.any((e) => e.contains('TATA-SALT-1KG')), isTrue);
    });

    test('duplicate SKU inside the file is rejected', () async {
      final before = await productCount();
      final rows = rowsOf(
        '$header\n'
        'First Copy,CSV-DUP-001,RRT-CSV-DUP1,Grocery,Tata,,pcs,10.00,12.00,15.00,2501,GST 5%,1\n'
        'Second Copy,CSV-DUP-001,RRT-CSV-DUP2,Grocery,Tata,,pcs,10.00,12.00,15.00,2501,GST 5%,1',
      );
      final validations = await csv.validateRows(db, rows);
      expect(validations[0].isValid, isTrue);
      expect(validations[1].isValid, isFalse);
      expect(
        validations[1].errors.any((e) => e.contains('appears twice')),
        isTrue,
      );
      final report = await csv.importRows(db, rows);
      expect(report.committed, isFalse);
      expect(await productCount(), before);
    });

    test('duplicate barcode vs the database is rejected', () async {
      final before = await productCount();
      // 8901030895005 is the seeded Tata Salt barcode.
      final rows = rowsOf(
        '$header\n'
        'Barcode Clash,CSV-BC-001,8901030895005,Grocery,Tata,,pcs,10.00,12.00,15.00,2501,GST 5%,1',
      );
      final validations = await csv.validateRows(db, rows);
      expect(validations.single.isValid, isFalse);
      expect(
        validations.single.errors.any((e) => e.contains('already registered')),
        isTrue,
      );
      final report = await csv.importRows(db, rows);
      expect(report.committed, isFalse);
      expect(await productCount(), before);
    });

    test('invalid category fails without createMissingTaxonomy, '
        'creates it with the flag', () async {
      final rows = rowsOf(
        '$header\n'
        'New Category Product,CSV-CAT-001,RRT-CSV-CAT1,Brand New Category,Tata,,pcs,10.00,12.00,15.00,2501,GST 5%,1',
      );
      final before = await productCount();
      final rejected = await csv.importRows(db, rows);
      expect(rejected.committed, isFalse);
      expect(await productCount(), before);
      expect(
        rejected.rowResults.single.errors.any(
          (e) => e.contains('Brand New Category'),
        ),
        isTrue,
      );

      final accepted = await csv.importRows(
        db,
        rows,
        createMissingTaxonomy: true,
      );
      expect(accepted.committed, isTrue);
      expect(accepted.imported, 1);
      expect(await productCount(), before + 1);
      final categories = await db.getAllCategories();
      expect(categories.any((c) => c.name == 'Brand New Category'), isTrue);
    });

    test('dry-run writes nothing', () async {
      final before = await productCount();
      final rows = rowsOf(twoValidRows());
      final report = await csv.importRows(db, rows, dryRun: true);
      expect(report.committed, isFalse);
      expect(report.imported, 0);
      expect(report.failed, 0);
      expect(await productCount(), before);
    });

    test('failed import rolls back (row count unchanged)', () async {
      // An archived category passes CSV validation (it exists by name)
      // but CatalogService rejects it at insert time — the failure must
      // roll back the whole transaction, including the valid first row.
      final store = await db.getStore();
      await db
          .into(db.categories)
          .insert(
            CategoriesCompanion.insert(
              id: 'archived-cat-id',
              storeId: store!.id,
              name: 'Archived Category',
              isActive: const Value(false),
            ),
          );
      final before = await productCount();
      final rows = rowsOf(
        '$header\n'
        'Rollback One,CSV-RB-001,RRT-CSV-RB1,Grocery,Tata,,pcs,10.00,12.00,15.00,2501,GST 5%,1\n'
        'Rollback Two,CSV-RB-002,RRT-CSV-RB2,Archived Category,Tata,,pcs,10.00,12.00,15.00,2501,GST 5%,1',
      );
      // Both rows validate clean — the failure only happens at insert.
      final validations = await csv.validateRows(db, rows);
      expect(validations.every((v) => v.isValid), isTrue);

      final report = await csv.importRows(db, rows);
      expect(report.committed, isFalse);
      expect(report.imported, 0);
      expect(await productCount(), before);
      // The valid first row must NOT be in the database either.
      final found = await db.queryProducts(query: 'CSV-RB-001');
      expect(found.items, isEmpty);
    });
  });

  group('CsvService parse', () {
    test('BOM handling', () {
      final parsed = csv.parse(
        '\uFEFF$header\n'
        'BOM Product,CSV-BOM-001,RRT-CSV-BOM1,Grocery,Tata,,pcs,10.00,12.00,15.00,2501,GST 5%,1',
      );
      expect(parsed.errors, isEmpty);
      expect(parsed.headers.first, 'name');
      expect(parsed.rows, hasLength(1));
      expect(parsed.rows.single.get('name'), 'BOM Product');
      expect(parsed.rows.single.get('sku'), 'CSV-BOM-001');
    });

    test('quoted fields with commas and embedded newlines', () {
      final parsed = csv.parse(
        '$header\n'
        '"Quoted, Product",CSV-Q-001,RRT-CSV-Q1,Grocery,Tata,"Description, with a comma",pcs,10.00,12.00,15.00,2501,GST 5%,1\n'
        'Multiline Product,CSV-Q-002,RRT-CSV-Q2,Grocery,Tata,"Line one\nLine two",pcs,10.00,12.00,15.00,2501,GST 5%,1',
      );
      expect(parsed.errors, isEmpty);
      expect(parsed.rows, hasLength(2));
      expect(parsed.rows[0].get('name'), 'Quoted, Product');
      expect(parsed.rows[0].get('description'), 'Description, with a comma');
      expect(parsed.rows[1].get('description'), 'Line one\nLine two');
    });

    test('template parses cleanly', () {
      final parsed = csv.parse(csv.templateCsv());
      expect(parsed.errors, isEmpty);
      expect(parsed.headers, kImportColumns);
      expect(parsed.rows, hasLength(2));
      expect(parsed.rows[0].get('name'), 'Tata Salt 1 kg');
      expect(parsed.rows[1].get('name'), 'Example, with comma');
      expect(
        parsed.rows[1].get('description'),
        'Description "quoted" and, with commas',
      );
    });
  });

  group('CsvService export', () {
    test('export escapes formula cells', () {
      final out = csv.exportProducts([
        {
          'name': '=SUM(A1:A2)',
          'sku': '+CMD',
          'barcode': '',
          'category': '',
          'brand': '',
          'description': '-2',
          'unit': 'pcs',
          'purchase_cost': '10.00',
          'selling_price': '12.00',
          'mrp': '15.00',
          'hsn': '',
          'gst_profile': '',
          'active': '1',
        },
        {
          'name': '@mention',
          'sku': 'NORMAL-001',
          'barcode': '',
          'category': '',
          'brand': '',
          'description': 'plain text',
          'unit': 'pcs',
          'purchase_cost': '1.00',
          'selling_price': '2.00',
          'mrp': '3.00',
          'hsn': '',
          'gst_profile': '',
          'active': '1',
        },
      ]);
      expect(out, contains("'=SUM(A1:A2)"));
      expect(out, contains("'+CMD"));
      expect(out, contains("'-2"));
      expect(out, contains("'@mention"));
      expect(out, contains('NORMAL-001'));
      expect(out, contains('plain text'));
    });

    test('escapeCell leaves normal values untouched', () {
      expect(CsvService.escapeCell('Tata Salt'), 'Tata Salt');
      expect(CsvService.escapeCell(''), '');
      expect(CsvService.escapeCell('12.50'), '12.50');
    });
  });
}
