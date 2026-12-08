import 'package:flutter_test/flutter_test.dart';
import 'package:roventis_retail/core/database/app_database.dart';

import 'test_setup.dart';

void main() {
  ensureSqlite3ForTests();
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase.memory();
    await db.seedIfEmpty();
  });

  tearDown(() async {
    await db.close();
  });

  group('Phase 1 database', () {
    test('seed creates the demo store, categories and 12 products', () async {
      expect(await db.getStore(), isNotNull);
      expect((await db.getActiveCategories()).length, 4);
      expect((await db.getActiveProducts()).length, 12);
      expect((await db.getTaxProfiles()).length, 4);
    });

    test('seed is idempotent — second call changes nothing', () async {
      await db.seedIfEmpty();
      expect((await db.getActiveProducts()).length, 12);
    });

    test('barcode lookup finds the right product', () async {
      final product = await db.findProductByBarcode('8901030895005');
      expect(product?.name, 'Tata Salt 1 kg');
      expect(await db.findProductByBarcode('0000000000000'), isNull);
    });

    test('search matches name and SKU, case-insensitive', () async {
      final byName = await db.searchProducts('tata');
      expect(byName.length, 2); // Tata Salt + Tata Gold Tea
      final bySku = await db.searchProducts('MAGGI');
      expect(bySku.length, 1);
      expect(bySku.first.sku, 'MAGGI-12PK');
    });

    test('duplicate barcode is rejected by the unique constraint', () async {
      final product = (await db.getActiveProducts()).first;
      await expectLater(
        () => db
            .into(db.productBarcodes)
            .insert(
              ProductBarcodesCompanion.insert(
                id: 'dup-test-id',
                productId: product.id,
                barcode: '8901030895005', // already used by Tata Salt
              ),
            ),
        throwsA(isA<Exception>()),
      );
    });

    test('stock ledger sums to the seeded opening stock', () async {
      final stock = await db.stockByProduct();
      expect(stock.length, 12);
      // Parle-G opened with 150 units = 150000 milli-units.
      final parleG = (await db.searchProducts('Parle-G')).first;
      expect(stock[parleG.id], 150000);
    });

    test('settings round-trip', () async {
      await db.setSetting('test_key', 'test_value');
      expect(await db.getSetting('test_key'), 'test_value');
      expect(await db.getSetting('missing_key'), isNull);
    });

    test('foreign keys are enforced', () async {
      // A stock movement for a non-existent product must fail.
      await expectLater(
        () => db
            .into(db.stockMovements)
            .insert(
              StockMovementsCompanion.insert(
                id: 'fk-test-id',
                storeId: 'no-such-store',
                productId: 'no-such-product',
                movementType: 'in',
                quantityDeltaMilli: 1000,
                balanceAfterMilli: 1000,
                createdAt: DateTime.now().toUtc(),
              ),
            ),
        throwsA(isA<Exception>()),
      );
    });
  });
}
