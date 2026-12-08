import 'dart:math';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roventis_retail/core/barcode/barcode.dart';
import 'package:roventis_retail/core/csv/csv_service.dart';
import 'package:roventis_retail/core/database/app_database.dart';

import 'test_setup.dart';

/// Phase 2 performance test: 10,000 synthetic catalog records.
///
/// Measures (and prints) real timings on this host; asserts generous
/// upper bounds so a loaded VM does not flake the suite. The printed
/// numbers are the measured results — do not quote them as benchmarks
/// for other hardware.
void main() {
  late AppDatabase db;
  const int recordCount = 10000;

  setUpAll(() async {
    ensureSqlite3ForTests();
    db = AppDatabase.memory();
    await db.seedIfEmpty();
    final storeId = (await db.select(db.stores).get()).single.id;
    // Batch-insert 10,000 synthetic products with valid EAN-13 barcodes.
    final stopwatch = Stopwatch()..start();
    final random = Random(42);
    await db.batch((batch) {
      for (var i = 0; i < recordCount; i++) {
        final id = 'perf-$i';
        final base = '89010${i.toString().padLeft(6, '0')}';
        // base is 11 digits; pad to 12 then append the GS1 check digit.
        final twelve = '0$base';
        final barcode = twelve + gs1CheckDigit(twelve).toString();
        batch.insert(
          db.products,
          ProductsCompanion.insert(
            id: id,
            storeId: storeId,
            name: 'Perf Product $i',
            sku: 'PERF-${i.toString().padLeft(6, '0')}',
            unit: const Value('pcs'),
            purchaseCostPaise: 10000 + random.nextInt(50000),
            sellingPricePaise: 20000 + random.nextInt(80000),
            mrpPaise: 25000 + random.nextInt(90000),
            isActive: Value(i % 10 != 0),
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ),
        );
        batch.insert(
          db.skuRegistry,
          SkuRegistryCompanion.insert(
            id: 'perf-sku-$i',
            storeId: storeId,
            sku: 'PERF-${i.toString().padLeft(6, '0')}',
            ownerType: 'product',
            ownerId: id,
            createdAt: DateTime.now(),
          ),
        );
        batch.insert(
          db.productBarcodes,
          ProductBarcodesCompanion.insert(
            id: 'perf-bc-$i',
            productId: id,
            barcode: barcode,
            normalized: Value(normalizeBarcode(barcode)),
            format: const Value('ean13'),
            isPrimary: const Value(true),
            isActive: const Value(true),
          ),
        );
      }
    });
    stopwatch.stop();
    // ignore: avoid_print
    print(
      'perf: inserted $recordCount products in '
      '${stopwatch.elapsedMilliseconds} ms',
    );
  });

  tearDownAll(() async {
    await db.close();
  });

  test('10k catalog: pagination, search, barcode lookup, counts', () async {
    final total = await db.countProducts();
    expect(total, recordCount + 12); // 12 demo products + 10,000 synthetic

    var sw = Stopwatch()..start();
    final page = await db.queryProducts(limit: 25, offset: 0);
    sw.stop();
    expect(page.items.length, 25);
    // ignore: avoid_print
    print('perf: page 1 (25 rows) in ${sw.elapsedMilliseconds} ms');
    expect(sw.elapsedMilliseconds, lessThan(5000));

    sw = Stopwatch()..start();
    final search = await db.queryProducts(
      query: 'PERF-000123',
      limit: 25,
      offset: 0,
    );
    sw.stop();
    expect(search.total, 1);
    // ignore: avoid_print
    print('perf: SKU search in ${sw.elapsedMilliseconds} ms');
    expect(sw.elapsedMilliseconds, lessThan(5000));

    sw = Stopwatch()..start();
    // Barcode for i=123, recomputed exactly as in setUpAll.
    final twelve = '089010000123';
    final barcode123 = twelve + gs1CheckDigit(twelve).toString();
    final found = await db.findProductByBarcode(barcode123);
    sw.stop();
    // ignore: avoid_print
    print('perf: barcode lookup in ${sw.elapsedMilliseconds} ms');
    expect(sw.elapsedMilliseconds, lessThan(5000));
    expect(found, isA<Product>());
    expect(found!.sku, 'PERF-000123');

    sw = Stopwatch()..start();
    final multi = await db.countProductsWithMultipleBarcodes();
    sw.stop();
    // ignore: avoid_print
    print(
      'perf: multi-barcode count ($multi) in '
      '${sw.elapsedMilliseconds} ms',
    );
    expect(sw.elapsedMilliseconds, lessThan(5000));
  });

  test('10k catalog: CSV parse + validate 500 rows', () async {
    final csv = CsvService();
    final buffer = StringBuffer()..writeln(kImportColumns.join(','));
    for (var i = 0; i < 500; i++) {
      buffer.writeln(
        'CSV Perf $i,CSV-${i.toString().padLeft(5, '0')},,Grocery,'
        'Generic,,pcs,10.00,15.00,20.00,,GST 5%,1',
      );
    }
    final sw = Stopwatch()..start();
    final parsed = csv.parse(buffer.toString());
    final validation = await csv.validateRows(db, parsed.rows);
    sw.stop();
    expect(parsed.rows.length, 500);
    expect(validation.every((v) => v.isValid), isTrue);
    // ignore: avoid_print
    print(
      'perf: CSV parse+validate 500 rows in '
      '${sw.elapsedMilliseconds} ms',
    );
    expect(sw.elapsedMilliseconds, lessThan(10000));
  });
}
