import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'app_database.dart';

/// Clearly-labelled DEMO dataset, seeded exactly once when the database is
/// empty. Every seeded row is ordinary Indian retail data; the UI badges it
/// as DEMO and Settings can wipe it. No sales are seeded — dashboard sales
/// start at ₹0 honestly (sales arrive in Phase 3).
Future<void> seedDemoData(AppDatabase db) async {
  final existing = await db.select(db.stores).get();
  if (existing.isNotEmpty) return;

  const uuid = Uuid();
  final now = DateTime.now().toUtc();

  await db.transaction(() async {
    final storeId = uuid.v4();
    await db
        .into(db.stores)
        .insert(
          StoresCompanion.insert(
            id: storeId,
            name: 'Roventis Demo Store',
            address: const Value('MG Road, Bengaluru, Karnataka 560001'),
            phone: const Value('+91 98765 43210'),
            email: const Value('demo@roventis.example'),
            gstin: const Value('29ABCDE1234F1Z5'),
            createdAt: now,
          ),
        );

    // Tax profiles — configurable data, not hardcoded rates in code.
    // Verify with a qualified tax professional before live use.
    final taxIds = <String, String>{};
    for (final (name, rateBps) in [
      ('GST Exempt (0%)', 0),
      ('GST 5%', 500),
      ('GST 12%', 1200),
      ('GST 18%', 1800),
    ]) {
      final id = uuid.v4();
      taxIds[name] = id;
      final half = rateBps ~/ 2;
      await db
          .into(db.taxProfiles)
          .insert(
            TaxProfilesCompanion.insert(
              id: id,
              name: name,
              rateBps: rateBps,
              cgstBps: half,
              sgstBps: half,
              igstBps: rateBps,
              effectiveFrom: DateTime.utc(2026, 4, 1),
            ),
          );
    }

    final categories = <String, String>{};
    for (final name in ['Grocery', 'Beverages', 'Personal Care', 'Household']) {
      final id = uuid.v4();
      categories[name] = id;
      await db
          .into(db.categories)
          .insert(
            CategoriesCompanion.insert(id: id, storeId: storeId, name: name),
          );
    }

    // (name, sku, category, brand, unit, costPaise, pricePaise, mrpPaise,
    //  tax, hsn, reorder, openingStock, barcode)
    final products = [
      (
        'Tata Salt 1 kg',
        'TATA-SALT-1KG',
        'Grocery',
        'Tata',
        'pcs',
        2400,
        2800,
        2800,
        'GST 5%',
        '2501',
        20,
        120,
        '8901030895008',
      ),
      (
        'Aashirvaad Atta 5 kg',
        'AASH-ATTA-5KG',
        'Grocery',
        'Aashirvaad',
        'pcs',
        24500,
        26900,
        27500,
        'GST 5%',
        '1101',
        10,
        48,
        '8901030895121',
      ),
      (
        'Basmati Rice 5 kg',
        'BASMATI-5KG',
        'Grocery',
        'India Gate',
        'pcs',
        52000,
        59900,
        64900,
        'GST 5%',
        '1006',
        8,
        32,
        '8901030895237',
      ),
      (
        'Sugar 1 kg',
        'SUGAR-1KG',
        'Grocery',
        'Generic',
        'pcs',
        4200,
        4800,
        5000,
        'GST 5%',
        '1701',
        20,
        95,
        '8901030895344',
      ),
      (
        'Tata Gold Tea 250 g',
        'TATA-TEA-250G',
        'Beverages',
        'Tata',
        'pcs',
        13500,
        15500,
        16500,
        'GST 5%',
        '0902',
        15,
        64,
        '8901030895451',
      ),
      (
        'Coca-Cola 750 ml',
        'COKE-750ML',
        'Beverages',
        'Coca-Cola',
        'pcs',
        3500,
        4000,
        4500,
        'GST 18%',
        '2202',
        24,
        88,
        '8901030895568',
      ),
      (
        'Maggi Noodles 12-Pack',
        'MAGGI-12PK',
        'Grocery',
        'Maggi',
        'pcs',
        12500,
        14400,
        15600,
        'GST 12%',
        '1902',
        12,
        56,
        '8901030895675',
      ),
      (
        'Amul Ghee 1 L',
        'AMUL-GHEE-1L',
        'Grocery',
        'Amul',
        'pcs',
        61000,
        65000,
        67500,
        'GST 12%',
        '0405',
        6,
        18,
        '8901030895782',
      ),
      (
        'Colgate MaxFresh 200 g',
        'COLGATE-200G',
        'Personal Care',
        'Colgate',
        'pcs',
        15500,
        18500,
        19900,
        'GST 18%',
        '3306',
        12,
        42,
        '8901030895899',
      ),
      (
        'Dove Soap 100 g (Pack of 3)',
        'DOVE-SOAP-3PK',
        'Personal Care',
        'Dove',
        'pcs',
        16500,
        19500,
        21000,
        'GST 18%',
        '3401',
        12,
        38,
        '8901030895906',
      ),
      (
        'Surf Excel 1 kg',
        'SURF-1KG',
        'Household',
        'Surf Excel',
        'pcs',
        11800,
        13500,
        14500,
        'GST 18%',
        '3402',
        10,
        44,
        '8901030896013',
      ),
      (
        'Parle-G Biscuits 200 g',
        'PARLE-G-200G',
        'Grocery',
        'Parle',
        'pcs',
        1800,
        2200,
        2500,
        'GST 5%',
        '1905',
        30,
        150,
        '8901030896120',
      ),
    ];

    for (final p in products) {
      final productId = uuid.v4();
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              id: productId,
              storeId: storeId,
              categoryId: Value(categories[p.$3]),
              name: p.$1,
              sku: p.$2,
              brand: Value(p.$4),
              unit: Value(p.$5),
              purchaseCostPaise: p.$6,
              sellingPricePaise: p.$7,
              mrpPaise: p.$8,
              taxProfileId: Value(taxIds[p.$9]),
              hsn: Value(p.$10),
              reorderLevel: Value(p.$11),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await db
          .into(db.productBarcodes)
          .insert(
            ProductBarcodesCompanion.insert(
              id: uuid.v4(),
              productId: productId,
              barcode: p.$13,
              isPrimary: const Value(true),
            ),
          );
      await db
          .into(db.stockMovements)
          .insert(
            StockMovementsCompanion.insert(
              id: uuid.v4(),
              storeId: storeId,
              productId: productId,
              movementType: 'opening',
              quantityDeltaMilli: p.$12 * 1000,
              balanceAfterMilli: p.$12 * 1000,
              note: const Value('Demo opening stock'),
              createdAt: now,
            ),
          );
    }

    await db
        .into(db.users)
        .insert(
          UsersCompanion.insert(
            id: uuid.v4(),
            name: 'Demo Owner',
            role: 'owner',
            createdAt: now,
          ),
        );
    await db.setSetting('demo_mode', '1');
    await db.setSetting('store_setup_done', '0');
    await db.recordAudit(
      action: 'seed_demo_data',
      entityType: 'store',
      entityId: storeId,
      detailsJson: '{"products": 12, "categories": 4}',
    );
  });
}
