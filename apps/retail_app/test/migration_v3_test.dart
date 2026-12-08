import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:roventis_retail/core/database/app_database.dart';

import 'test_setup.dart';

/// Migration v2 -> v3 against a genuine Phase 2 database file
/// (test/fixtures/v2_demo.db — 12 demo products, user_version = 2,
/// generated from the seeded v2 schema before the v3 bump).
void main() {
  setUpAll(ensureSqlite3ForTests);

  late Directory tempDir;
  late File migratedFile;
  late AppDatabase db;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('rr_migration_v3_');
    final fixture = File('test/fixtures/v2_demo.db');
    expect(fixture.existsSync(), isTrue, reason: 'v2 fixture missing');
    migratedFile = File('${tempDir.path}/migrated.db');
    await fixture.copy(migratedFile.path);
    db = AppDatabase.file(migratedFile);
  });

  tearDown(() async {
    await db.close();
    await tempDir.delete(recursive: true);
  });

  test('v2 database upgrades to v3', () async {
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.read<int>('user_version'), 3);
    final tables = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND "
          "name IN ('sales', 'sale_items', 'payments', 'invoice_counters')",
        )
        .get();
    expect(tables.length, 4);
  });

  test('migration preserves all v2 data', () async {
    expect(await db.countProducts(), 12);
    expect((await db.select(db.stores).get()).length, 1);
    expect((await db.select(db.categories).get()).length, 4);
    expect((await db.select(db.taxProfiles).get()).length, 4);
    expect((await db.select(db.productBarcodes).get()).length, 12);
    expect((await db.select(db.stockMovements).get()).length, 12);
    expect((await db.getAllBrands()).length, 11);
    expect((await db.getAllHsn()).length, 12);
    expect((await db.select(db.skuRegistry).get()).length, 12);
    expect(await db.getSetting('demo_mode'), '1');
    final stock = await db.stockByProduct();
    expect(stock.values.reduce((a, b) => a + b), 795000);
    // v3 sales tables start empty.
    expect((await db.select(db.sales).get()).isEmpty, isTrue);
    expect((await db.select(db.saleItems).get()).isEmpty, isTrue);
    expect((await db.select(db.payments).get()).isEmpty, isTrue);
    expect((await db.select(db.invoiceCounters).get()).isEmpty, isTrue);
    // The v2 -> v3 step is audited.
    final audit = await db.select(db.auditLog).get();
    expect(audit.any((a) => a.action == 'migrate_schema_v2_to_v3'), isTrue);
  });

  test('reopening the migrated database works', () async {
    await db.close();
    db = AppDatabase.file(migratedFile);
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.read<int>('user_version'), 3);
    expect(await db.countProducts(), 12);
    expect((await db.select(db.sales).get()).isEmpty, isTrue);
  });

  test('seedIfEmpty is a no-op on the migrated database', () async {
    await db.seedIfEmpty();
    expect(await db.countProducts(), 12);
    expect((await db.select(db.stores).get()).length, 1);
  });

  Future<String> insertSale({
    required String invoiceNumber,
    required String idempotencyKey,
  }) async {
    final store = await db.getStore();
    final id = 'sale-$invoiceNumber';
    await db
        .into(db.sales)
        .insert(
          SalesCompanion.insert(
            id: id,
            storeId: store!.id,
            invoiceNumber: invoiceNumber,
            financialYear: '2026-27',
            invoiceSeries: 'RVT',
            subtotalPaise: 10000,
            itemDiscountPaise: 0,
            billDiscountPaise: 0,
            taxablePaise: 8475,
            cgstPaise: 762,
            sgstPaise: 763,
            igstPaise: 0,
            totalTaxPaise: 1525,
            roundOffPaise: 0,
            grandTotalPaise: 10000,
            paidPaise: 10000,
            idempotencyKey: idempotencyKey,
            createdAt: DateTime.now().toUtc(),
          ),
        );
    return id;
  }

  test('duplicate invoice number is rejected', () async {
    await insertSale(
      invoiceNumber: 'RVT/2026-27/000001',
      idempotencyKey: 'key-1',
    );
    expect(
      () => insertSale(
        invoiceNumber: 'RVT/2026-27/000001',
        idempotencyKey: 'key-2',
      ),
      throwsA(isA<Exception>()),
    );
    expect((await db.select(db.sales).get()).length, 1);
  });

  test('duplicate idempotency key is rejected', () async {
    await insertSale(
      invoiceNumber: 'RVT/2026-27/000001',
      idempotencyKey: 'key-1',
    );
    expect(
      () => insertSale(
        invoiceNumber: 'RVT/2026-27/000002',
        idempotencyKey: 'key-1',
      ),
      throwsA(isA<Exception>()),
    );
    expect((await db.select(db.sales).get()).length, 1);
  });

  test('sale item foreign keys are enforced', () async {
    final product = (await db.getActiveProducts()).first;
    expect(
      () => db
          .into(db.saleItems)
          .insert(
            SaleItemsCompanion.insert(
              id: 'item-bad-sale',
              saleId: 'no-such-sale',
              productId: product.id,
              productName: product.name,
              sku: product.sku,
              quantityMilli: 1000,
              unitPricePaise: 10000,
              discountPaise: 0,
              taxablePaise: 8475,
              rateBps: 1800,
              cgstPaise: 762,
              sgstPaise: 763,
              igstPaise: 0,
              lineTotalPaise: 10000,
            ),
          ),
      throwsA(isA<Exception>()),
    );
    expect((await db.select(db.saleItems).get()).isEmpty, isTrue);
  });

  test('fresh v3 database has empty sales tables', () async {
    final fresh = AppDatabase.memory();
    addTearDown(fresh.close);
    await fresh.seedIfEmpty();
    expect(await fresh.countProducts(), 12);
    expect((await fresh.select(fresh.sales).get()).isEmpty, isTrue);
    expect((await fresh.select(fresh.invoiceCounters).get()).isEmpty, isTrue);
  });
}
