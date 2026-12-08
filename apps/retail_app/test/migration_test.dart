import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roventis_retail/core/database/app_database.dart';

import 'test_setup.dart';

/// Migration v1 -> v3 (via v2) against a genuine Phase 1 database file
/// (test/fixtures/v1_demo.db — 12 demo products, user_version = 1).
/// The v1 -> v2 step is unchanged; the database now lands on schema v3,
/// which adds the empty sales tables on top of the preserved v2 data.
void main() {
  setUpAll(ensureSqlite3ForTests);

  late Directory tempDir;
  late File migratedFile;
  late AppDatabase db;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('rr_migration_');
    final fixture = File('test/fixtures/v1_demo.db');
    expect(fixture.existsSync(), isTrue, reason: 'v1 fixture missing');
    migratedFile = File('${tempDir.path}/migrated.db');
    await fixture.copy(migratedFile.path);
    db = AppDatabase.file(migratedFile);
  });

  tearDown(() async {
    await db.close();
    await tempDir.delete(recursive: true);
  });

  test('v1 database upgrades to v3', () async {
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.read<int>('user_version'), 3);
    // v3 sales tables exist and start empty on a migrated database.
    expect((await db.select(db.sales).get()).isEmpty, isTrue);
    expect((await db.select(db.saleItems).get()).isEmpty, isTrue);
    expect((await db.select(db.payments).get()).isEmpty, isTrue);
    expect((await db.select(db.invoiceCounters).get()).isEmpty, isTrue);
  });

  test('migration preserves all v1 data', () async {
    expect(await db.countProducts(), 12);
    expect((await db.select(db.stores).get()).length, 1);
    expect((await db.select(db.categories).get()).length, 4);
    expect((await db.select(db.taxProfiles).get()).length, 4);
    expect((await db.select(db.productBarcodes).get()).length, 12);
    expect((await db.select(db.stockMovements).get()).length, 12);
    expect(await db.getSetting('demo_mode'), '1');
    final stock = await db.stockByProduct();
    expect(stock.values.reduce((a, b) => a + b), 795000);
    // 12 products' opening stock in milli-units: 120+48+32+95+64+88+56+18
    // +42+38+44+150 = 795 units.
  });

  test('migration backfills brands from product brand names', () async {
    final brands = await db.getAllBrands();
    expect(brands.length, 11);
    expect(brands.map((b) => b.name), containsAll(['Tata', 'Amul', 'Parle']));
    // Every demo product is linked to its brand row.
    final products = await db.getActiveProducts();
    expect(products.every((p) => p.brandId != null), isTrue);
    final tata = brands.firstWhere((b) => b.name == 'Tata');
    final tataProducts = products.where((p) => p.brandId == tata.id);
    expect(tataProducts.length, 2); // Tata Salt + Tata Gold Tea
  });

  test('migration backfills HSN classifications', () async {
    final hsn = await db.getAllHsn();
    expect(hsn.length, 12);
    final products = await db.getActiveProducts();
    expect(products.every((p) => p.hsnClassificationId != null), isTrue);
  });

  test('migration backfills the SKU registry', () async {
    final registry = await db.select(db.skuRegistry).get();
    expect(registry.length, 12);
    expect(registry.every((r) => r.ownerType == 'product'), isTrue);
    // Normalized SKU availability now reflects the seeded products.
    final store = await db.getStore();
    expect(await db.isSkuAvailable(store!.id, 'TATA-SALT-1KG'), isFalse);
    final saltEntry = registry.firstWhere((r) => r.sku == 'TATA-SALT-1KG');
    expect(
      await db.isSkuAvailable(
        store.id,
        'TATA-SALT-1KG',
        excludeOwnerId: saltEntry.ownerId,
      ),
      isTrue,
    );
    expect(await db.isSkuAvailable(store.id, 'BRAND-NEW-SKU'), isTrue);
  });

  test('migration backfills barcode normalization and format', () async {
    final barcodes = await db.getAllBarcodes();
    expect(barcodes.length, 12);
    expect(barcodes.every((b) => b.isActive), isTrue);
    expect(barcodes.every((b) => b.normalized.isNotEmpty), isTrue);
    expect(barcodes.every((b) => b.format == 'ean13'), isTrue);
    expect(barcodes.every((b) => b.isPrimary), isTrue);
    // Normalized lookup works for a seeded barcode.
    final found = await db.findProductByBarcode('8901030895008');
    expect(found?.name, 'Tata Salt 1 kg');
  });

  test('migration records an audit event and does not re-seed', () async {
    final audit = await db.select(db.auditLog).get();
    expect(audit.any((a) => a.action == 'migrate_schema_v1_to_v2'), isTrue);
    // seedIfEmpty must be a no-op on the migrated database.
    await db.seedIfEmpty();
    expect(await db.countProducts(), 12);
    expect((await db.select(db.stores).get()).length, 1);
  });

  test('normalized barcode uniqueness is enforced after migration', () async {
    final product = (await db.getActiveProducts()).first;
    // Same digits with spaces/hyphens normalizes identically -> rejected.
    expect(
      () async => await db
          .into(db.productBarcodes)
          .insert(
            ProductBarcodesCompanion.insert(
              id: 'test-dup-barcode',
              productId: product.id,
              barcode: '8901 0308 9500 8',
              normalized: const Value('8901030895008'),
              format: const Value('ean13'),
            ),
          ),
      throwsA(isA<Exception>()),
    );
  });

  test('fresh v3 database seeds brands, HSN and registry', () async {
    final fresh = AppDatabase.memory();
    addTearDown(fresh.close);
    await fresh.seedIfEmpty();
    expect((await fresh.getAllBrands()).length, 11);
    expect((await fresh.getAllHsn()).length, 12);
    expect((await fresh.select(fresh.skuRegistry).get()).length, 12);
    expect(await fresh.countProducts(), 12);
  });
}
