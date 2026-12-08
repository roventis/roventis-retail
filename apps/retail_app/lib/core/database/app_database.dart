import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:uuid/uuid.dart';

import '../barcode/barcode.dart';
import '../catalog/sku.dart';
import '../storage/data_directory.dart';
import 'seed.dart';

part 'app_database.g.dart';

// ---------------------------------------------------------------------------
// Tables — Phase 2 schema v2. See docs/database/PHASE_2_SCHEMA_CHANGES.md.
// Money: INTEGER paise. Ids: UUID text. Timestamps: DateTime (UTC).
// v1 tables are unchanged except for the additive columns noted below;
// v2 adds: brands, sku_registry, product_variants, hsn_classifications,
// product_images, scan_events. Migration v1 -> v2 is in _migrateV1ToV2.
// ---------------------------------------------------------------------------

class Stores extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get address => text().nullable()();
  TextColumn get phone => text().nullable()();
  TextColumn get email => text().nullable()();
  TextColumn get gstin => text().nullable()();
  TextColumn get currency => text().withDefault(const Constant('INR'))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class Users extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get pinHash => text().nullable()();
  TextColumn get role =>
      text()(); // owner|admin|manager|cashier|inventory|accountant
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class Categories extends Table {
  TextColumn get id => text()();
  TextColumn get storeId => text().references(Stores, #id)();
  TextColumn get name => text()();
  TextColumn get parentId => text().nullable().references(Categories, #id)();
  // v2 additions:
  TextColumn get description => text().nullable()();
  TextColumn get icon =>
      text().nullable()(); // Material icon name, e.g. 'shopping_basket'
  DateTimeColumn get updatedAt => dateTime().nullable()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
    {storeId, name},
  ];
}

class Brands extends Table {
  TextColumn get id => text()();
  TextColumn get storeId => text().references(Stores, #id)();
  TextColumn get name => text()();
  // Normalized for duplicate prevention: trimmed, single spaces, lowercase.
  TextColumn get normalizedName => text()();
  TextColumn get description => text().nullable()();
  TextColumn get logoPath =>
      text().nullable()(); // relative path under app data
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
    {storeId, normalizedName},
  ];
}

class Products extends Table {
  TextColumn get id => text()();
  TextColumn get storeId => text().references(Stores, #id)();
  TextColumn get categoryId => text().nullable().references(Categories, #id)();
  TextColumn get name => text()();
  TextColumn get sku => text()();
  TextColumn get description => text().nullable()();
  TextColumn get brand =>
      text().nullable()(); // display cache; source of truth is brandId
  TextColumn get unit => text().withDefault(const Constant('pcs'))();
  IntColumn get purchaseCostPaise => integer()();
  IntColumn get sellingPricePaise => integer()();
  IntColumn get mrpPaise => integer()();
  TextColumn get taxProfileId =>
      text().nullable().references(TaxProfiles, #id)();
  TextColumn get hsn => text().nullable()();
  IntColumn get reorderLevel => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  // v2 additions:
  TextColumn get brandId => text().nullable().references(Brands, #id)();
  // simple | variable
  TextColumn get productType => text().withDefault(const Constant('simple'))();
  // Relative path of the primary image under the app-data images directory.
  TextColumn get imagePath => text().nullable()();
  TextColumn get hsnClassificationId =>
      text().nullable().references(HsnClassifications, #id)();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
    {storeId, sku},
  ];
}

/// Shared SKU registry: one normalized SKU belongs to exactly one catalog
/// identity (a product or a variant) per store. Products keep their own
/// {store, sku} unique key as defence in depth; the registry is what
/// prevents a variant SKU colliding with a product SKU (and vice versa).
class SkuRegistry extends Table {
  TextColumn get id => text()();
  TextColumn get storeId => text().references(Stores, #id)();
  TextColumn get sku => text()(); // normalized (see core/catalog/sku.dart)
  TextColumn get ownerType => text()(); // product | variant
  TextColumn get ownerId => text()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
    {storeId, sku},
  ];
}

class ProductVariants extends Table {
  TextColumn get id => text()();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get name => text()();
  TextColumn get sku => text()();

  /// Structured attributes as JSON: a list of {"name": ..., "value": ...}
  /// pairs, validated by the variant service. Never arbitrary JSON.
  TextColumn get attributesJson => text().withDefault(const Constant('[]'))();
  IntColumn get purchaseCostPaise => integer().withDefault(const Constant(0))();
  IntColumn get sellingPricePaise => integer()();
  IntColumn get mrpPaise => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
    {productId, sku},
  ];
}

class ProductBarcodes extends Table {
  TextColumn get id => text()();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get barcode => text().unique()();
  BoolColumn get isPrimary => boolean().withDefault(const Constant(false))();
  // v2 additions:
  /// Normalized value (see core/barcode/barcode.dart). Uniqueness among
  /// ACTIVE barcodes is enforced by the partial unique index
  /// idx_barcodes_normalized_active (created in migration + onCreate).
  TextColumn get normalized => text().withDefault(const Constant(''))();
  // ean8 | ean13 | upca | upce | code39 | code128 | internal | unknown
  TextColumn get format => text().withDefault(const Constant('unknown'))();
  TextColumn get variantId =>
      text().nullable().references(ProductVariants, #id)();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  // Nullable (not DEFAULT CURRENT_TIMESTAMP): SQLite forbids ADD COLUMN
  // with a non-constant default, and the migration adds this column.
  // The service always supplies a value for new barcodes.
  DateTimeColumn get createdAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

class TaxProfiles extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  IntColumn get rateBps => integer()(); // 1800 = 18%
  IntColumn get cgstBps => integer()();
  IntColumn get sgstBps => integer()();
  IntColumn get igstBps => integer()();
  BoolColumn get isInclusive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get effectiveFrom => dateTime()();
  DateTimeColumn get effectiveTo => dateTime().nullable()();
  // v2 additions:
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get updatedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

class HsnClassifications extends Table {
  TextColumn get id => text()();
  TextColumn get storeId => text().references(Stores, #id)();
  TextColumn get code => text()(); // e.g. 1006, 2202; SAC codes allowed too
  TextColumn get description => text().nullable()();
  TextColumn get type =>
      text().withDefault(const Constant('HSN'))(); // HSN | SAC
  TextColumn get notes => text().nullable()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
    {storeId, code},
  ];
}

class ProductImages extends Table {
  TextColumn get id => text()();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get fileName => text()();

  /// Relative path under the app-documents product-images directory.
  /// Never an absolute external path.
  TextColumn get relativePath => text()();
  BoolColumn get isPrimary => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class ScanEvents extends Table {
  TextColumn get id => text()();
  TextColumn get storeId => text().references(Stores, #id)();
  TextColumn get barcodeNormalized => text()();
  TextColumn get result => text()(); // found | unknown
  TextColumn get productId => text().nullable().references(Products, #id)();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class StockMovements extends Table {
  TextColumn get id => text()();
  TextColumn get storeId => text().references(Stores, #id)();
  TextColumn get productId => text().references(Products, #id)();
  // opening|in|out|adjustment|damage|expired|transfer|sale|purchase|return
  TextColumn get movementType => text()();
  // Milli-units: 1000 = 1 unit. Supports weighted goods later.
  IntColumn get quantityDeltaMilli => integer()();
  IntColumn get balanceAfterMilli => integer()();
  TextColumn get referenceType => text().nullable()();
  TextColumn get referenceId => text().nullable()();
  TextColumn get note => text().nullable()();
  TextColumn get createdBy => text().nullable().references(Users, #id)();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class Settings extends Table {
  TextColumn get keyName => text()();
  TextColumn get value => text()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {keyName};
}

class AuditLog extends Table {
  TextColumn get id => text()();
  TextColumn get actorId => text().nullable().references(Users, #id)();
  TextColumn get action => text()();
  TextColumn get entityType => text()();
  TextColumn get entityId => text().nullable()();
  TextColumn get detailsJson => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

// ---------------------------------------------------------------------------
// Phase 3 tables (schema v3): sales, sale items, payments, invoice counters.
// All money is INTEGER paise. A sale is the immutable record of a completed
// checkout; its items carry full product/tax snapshots so a later product
// or tax-profile edit can never rewrite history.
// ---------------------------------------------------------------------------

class Sales extends Table {
  TextColumn get id => text()();
  TextColumn get storeId => text().references(Stores, #id)();
  TextColumn get invoiceNumber => text().unique()(); // e.g. RVT/2026-27/000001
  TextColumn get financialYear => text()(); // e.g. 2026-27
  TextColumn get invoiceSeries => text()(); // configurable prefix, e.g. RVT
  TextColumn get customerName => text().nullable()();
  IntColumn get subtotalPaise => integer()();
  IntColumn get itemDiscountPaise => integer()();
  IntColumn get billDiscountPaise => integer()();
  IntColumn get taxablePaise => integer()();
  IntColumn get cgstPaise => integer()();
  IntColumn get sgstPaise => integer()();
  IntColumn get igstPaise => integer()();
  IntColumn get totalTaxPaise => integer()();
  // Phase 3 rounding policy: no bill-level rupee rounding; the grand total
  // is the exact sum of rounded line totals, so this is always 0. Stored
  // explicitly so the policy is visible in the data.
  IntColumn get roundOffPaise => integer()();
  IntColumn get grandTotalPaise => integer()();
  IntColumn get paidPaise => integer()();
  TextColumn get paymentStatus => text().withDefault(const Constant('paid'))();
  TextColumn get saleStatus =>
      text().withDefault(const Constant('completed'))();
  TextColumn get idempotencyKey => text().unique()();
  TextColumn get supplyType => text().withDefault(const Constant('intra'))();
  TextColumn get storeStateCode => text().nullable()();
  TextColumn get customerStateCode => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class SaleItems extends Table {
  TextColumn get id => text()();
  TextColumn get saleId => text().references(Sales, #id)();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get variantId =>
      text().nullable().references(ProductVariants, #id)();
  TextColumn get productName => text()();
  TextColumn get sku => text()();
  // Milli-units: 1000 = 1 unit (matches stock_movements).
  IntColumn get quantityMilli => integer()();
  IntColumn get unitPricePaise => integer()();
  IntColumn get discountPaise => integer()();
  IntColumn get taxablePaise => integer()();
  IntColumn get rateBps => integer()();
  TextColumn get taxProfileId => text().nullable()();
  TextColumn get hsn => text().nullable()();
  IntColumn get cgstPaise => integer()();
  IntColumn get sgstPaise => integer()();
  IntColumn get igstPaise => integer()();
  IntColumn get lineTotalPaise => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

class Payments extends Table {
  TextColumn get id => text()();
  TextColumn get saleId => text().references(Sales, #id)();
  TextColumn get method => text()(); // cash | upi | card
  IntColumn get amountPaise => integer()();
  TextColumn get reference => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('recorded'))();
  // Manual cashier confirmation in Phase 3 — no gateway exists, so no
  // payment is ever presented as bank-verified.
  TextColumn get confirmationType =>
      text().withDefault(const Constant('manual'))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Sequential invoice allocation. One row per (series, financial year);
/// the row is updated FIRST inside the checkout transaction, which takes
/// the write lock before any stock read is trusted (see
/// docs/phase_3/PHASE_3_CHECKOUT_TRANSACTION.md).
class InvoiceCounters extends Table {
  TextColumn get id => text()();
  TextColumn get series => text()();
  TextColumn get financialYear => text()();
  IntColumn get lastSequence => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
    {series, financialYear},
  ];
}

// ---------------------------------------------------------------------------
// Database
// ---------------------------------------------------------------------------

@DriftDatabase(
  tables: [
    Stores,
    Users,
    Categories,
    Brands,
    Products,
    SkuRegistry,
    ProductVariants,
    ProductBarcodes,
    TaxProfiles,
    HsnClassifications,
    ProductImages,
    ScanEvents,
    StockMovements,
    Settings,
    AuditLog,
    Sales,
    SaleItems,
    Payments,
    InvoiceCounters,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());

  /// Open a database file directly (used by the migration test and by
  /// future backup/restore flows).
  AppDatabase.file(File file) : super(NativeDatabase(file));

  /// In-memory database for tests.
  AppDatabase.memory() : super(NativeDatabase.memory());

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (Migrator m) async {
      await m.createAll();
      await _createBarcodeIndex(m.database);
    },
    onUpgrade: (Migrator m, int from, int to) async {
      if (from == 1 && to >= 2) {
        await _migrateV1ToV2(m);
      }
      if (from <= 2 && to >= 3) {
        await _migrateV2ToV3(m);
      }
    },
    beforeOpen: (details) async {
      // Per-connection integrity settings (sqlite-development skill):
      // foreign keys ON, WAL journal, busy timeout for concurrent writers.
      await customStatement('PRAGMA foreign_keys = ON');
      await customStatement('PRAGMA journal_mode = WAL');
      await customStatement('PRAGMA busy_timeout = 5000');
    },
  );

  /// Partial unique index: one normalized barcode may belong to exactly one
  /// ACTIVE catalog identity. Deactivated barcodes do not block reuse, and
  /// archived products keep their barcodes (they stay active until the
  /// barcode itself is deactivated — archiving a product never releases
  /// its barcodes).
  static Future<void> _createBarcodeIndex(GeneratedDatabase db) {
    return db.customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_barcodes_normalized_active '
      'ON product_barcodes (normalized) WHERE is_active = 1',
    );
  }

  /// v1 -> v2. Additive only: no table is dropped, no row is deleted.
  /// Runs inside Drift's migration transaction — no nested transaction here.
  Future<void> _migrateV1ToV2(Migrator m) async {
    // 1. New tables.
    await m.createTable(brands);
    await m.createTable(skuRegistry);
    await m.createTable(productVariants);
    await m.createTable(hsnClassifications);
    await m.createTable(productImages);
    await m.createTable(scanEvents);

    // 2. New columns on existing tables.
    await m.addColumn(categories, categories.description);
    await m.addColumn(categories, categories.icon);
    await m.addColumn(categories, categories.updatedAt);
    await m.addColumn(products, products.brandId);
    await m.addColumn(products, products.productType);
    await m.addColumn(products, products.imagePath);
    await m.addColumn(products, products.hsnClassificationId);
    await m.addColumn(productBarcodes, productBarcodes.normalized);
    await m.addColumn(productBarcodes, productBarcodes.format);
    await m.addColumn(productBarcodes, productBarcodes.variantId);
    await m.addColumn(productBarcodes, productBarcodes.isActive);
    await m.addColumn(productBarcodes, productBarcodes.createdAt);
    await m.addColumn(taxProfiles, taxProfiles.isActive);
    await m.addColumn(taxProfiles, taxProfiles.updatedAt);

    final now = DateTime.now().toUtc();
    const uuid = Uuid();

    // 3. Brands: one brand row per distinct existing product.brand
    // (normalized name dedupes casing/whitespace), then link products.
    final brandRows = await customSelect(
      'SELECT DISTINCT brand FROM products WHERE brand IS NOT NULL '
      'AND TRIM(brand) != \'\'',
      readsFrom: {products},
    ).get();
    final brandIdByNormalized = <String, String>{};
    for (final row in brandRows) {
      final display = (row.read<String>('brand')).trim();
      final normalized = normalizeBrandName(display);
      if (brandIdByNormalized.containsKey(normalized)) continue;
      final id = uuid.v4();
      brandIdByNormalized[normalized] = id;
      final storeId =
          (await (select(products)
                    ..where((p) => p.brand.equals(display))
                    ..limit(1))
                  .getSingle())
              .storeId;
      await into(brands).insert(
        BrandsCompanion.insert(
          id: id,
          storeId: storeId,
          name: display,
          normalizedName: normalized,
          createdAt: now,
        ),
      );
    }
    // Brand linking, row by row by normalized name (SQLite `=` on TEXT is
    // case-sensitive, so normalized comparison must happen in Dart).
    final allProducts = await select(products).get();
    for (final product in allProducts) {
      final b = product.brand;
      if (b == null || b.trim().isEmpty) continue;
      final id = brandIdByNormalized[normalizeBrandName(b)];
      if (id != null && product.brandId != id) {
        await (update(products)..where((p) => p.id.equals(product.id))).write(
          ProductsCompanion(brandId: Value(id)),
        );
      }
    }

    // 4. HSN classifications from distinct existing product HSN codes.
    final hsnRows = await customSelect(
      'SELECT DISTINCT hsn FROM products WHERE hsn IS NOT NULL '
      'AND TRIM(hsn) != \'\'',
      readsFrom: {products},
    ).get();
    final hsnIdByCode = <String, String>{};
    for (final row in hsnRows) {
      final code = row.read<String>('hsn').trim();
      if (hsnIdByCode.containsKey(code)) continue;
      final id = uuid.v4();
      hsnIdByCode[code] = id;
      final storeId =
          (await (select(products)
                    ..where((p) => p.hsn.equals(code))
                    ..limit(1))
                  .getSingle())
              .storeId;
      await into(hsnClassifications).insert(
        HsnClassificationsCompanion.insert(
          id: id,
          storeId: storeId,
          code: code,
          createdAt: now,
        ),
      );
    }
    for (final product in allProducts) {
      final code = product.hsn;
      if (code == null || code.trim().isEmpty) continue;
      final id = hsnIdByCode[code.trim()];
      if (id != null && product.hsnClassificationId != id) {
        await (update(products)..where((p) => p.id.equals(product.id))).write(
          ProductsCompanion(hsnClassificationId: Value(id)),
        );
      }
    }

    // 5. SKU registry from existing products (normalized SKUs).
    for (final product in allProducts) {
      await into(skuRegistry).insert(
        SkuRegistryCompanion.insert(
          id: uuid.v4(),
          storeId: product.storeId,
          sku: normalizeSku(product.sku),
          ownerType: 'product',
          ownerId: product.id,
          createdAt: now,
        ),
      );
    }

    // 6. Backfill barcode normalization + format for existing barcodes.
    final existingBarcodes = await select(productBarcodes).get();
    for (final bc in existingBarcodes) {
      await (update(productBarcodes)..where((b) => b.id.equals(bc.id))).write(
        ProductBarcodesCompanion(
          normalized: Value(normalizeBarcode(bc.barcode)),
          format: Value(detectBarcodeFormat(bc.barcode).name),
          isActive: const Value(true),
          createdAt: Value(now),
        ),
      );
    }

    // 7. The partial unique index enforcing normalized barcode uniqueness.
    await _createBarcodeIndex(this);

    await recordAudit(
      action: 'migrate_schema_v1_to_v2',
      entityType: 'database',
      detailsJson:
          '{"brands": ${brandIdByNormalized.length}, '
          '"hsn": ${hsnIdByCode.length}, '
          '"sku_registry": ${allProducts.length}, '
          '"barcodes": ${existingBarcodes.length}}',
    );
  }

  /// v2 -> v3. Additive only: creates the four sales tables. No existing
  /// table is altered and no row is touched — the stock ledger, catalog,
  /// tax profiles and audit history are preserved exactly.
  Future<void> _migrateV2ToV3(Migrator m) async {
    await m.createTable(sales);
    await m.createTable(saleItems);
    await m.createTable(payments);
    await m.createTable(invoiceCounters);
    await recordAudit(
      action: 'migrate_schema_v2_to_v3',
      entityType: 'database',
      detailsJson:
          '{"tables": ["sales", "sale_items", "payments", '
          '"invoice_counters"]}',
    );
  }

  // -- Phase 1 queries (unchanged behaviour) --------------------------------

  Future<Store?> getStore() async {
    final rows = await select(stores).get();
    return rows.isEmpty ? null : rows.first;
  }

  Future<List<Category>> getActiveCategories() {
    return (select(categories)..where((c) => c.isActive.equals(true))).get();
  }

  Future<List<Product>> getActiveProducts() {
    return (select(products)
          ..where((pr) => pr.isActive.equals(true))
          ..orderBy([(pr) => OrderingTerm.asc(pr.name)]))
        .get();
  }

  Future<List<Product>> searchProducts(String query) {
    final like = '%${query.trim().toLowerCase()}%';
    // SQLite LIKE is ASCII case-insensitive, so no lower() is needed.
    return (select(products)
          ..where(
            (pr) =>
                pr.isActive.equals(true) &
                (pr.name.like(like) | pr.sku.like(like)),
          )
          ..orderBy([(pr) => OrderingTerm.asc(pr.name)]))
        .get();
  }

  /// Barcode lookup resolves product barcodes AND variant barcodes
  /// (a variant barcode returns its parent product). Only active
  /// barcodes match. Returns null when nothing matches.
  Future<Product?> findProductByBarcode(String barcode) async {
    final normalized = normalizeBarcode(barcode);
    final rows =
        await (select(productBarcodes)..where(
              (b) => b.normalized.equals(normalized) & b.isActive.equals(true),
            ))
            .get();
    if (rows.isEmpty) return null;
    return (select(
      products,
    )..where((pr) => pr.id.equals(rows.first.productId))).getSingleOrNull();
  }

  /// Variant (if any) behind a barcode, for the scanner result screen.
  Future<ProductVariant?> findVariantByBarcode(String barcode) async {
    final normalized = normalizeBarcode(barcode);
    final rows =
        await (select(productBarcodes)..where(
              (b) =>
                  b.normalized.equals(normalized) &
                  b.isActive.equals(true) &
                  b.variantId.isNotNull(),
            ))
            .get();
    if (rows.isEmpty) return null;
    return (select(
      productVariants,
    )..where((v) => v.id.equals(rows.first.variantId!))).getSingleOrNull();
  }

  Future<List<ProductBarcode>> barcodesFor(String productId) {
    return (select(
      productBarcodes,
    )..where((b) => b.productId.equals(productId))).get();
  }

  Future<List<TaxProfile>> getTaxProfiles() {
    return (select(
      taxProfiles,
    )..orderBy([(t) => OrderingTerm.asc(t.rateBps)])).get();
  }

  /// Current stock per product, derived from the append-only ledger.
  /// Returns productId -> quantity in milli-units.
  Future<Map<String, int>> stockByProduct() async {
    final rows = await customSelect(
      'SELECT product_id AS pid, COALESCE(SUM(quantity_delta_milli), 0) AS qty '
      'FROM stock_movements GROUP BY product_id',
      readsFrom: {stockMovements},
    ).get();
    return {for (final r in rows) r.read<String>('pid'): r.read<int>('qty')};
  }

  Future<String?> getSetting(String key) async {
    final row = await (select(
      settings,
    )..where((s) => s.keyName.equals(key))).getSingleOrNull();
    return row?.value;
  }

  Future<void> setSetting(String key, String value) async {
    await into(settings).insertOnConflictUpdate(
      SettingsCompanion.insert(
        keyName: key,
        value: value,
        updatedAt: DateTime.now().toUtc(),
      ),
    );
  }

  Future<void> recordAudit({
    required String action,
    required String entityType,
    String? entityId,
    String? actorId,
    String? detailsJson,
  }) {
    return into(auditLog).insert(
      AuditLogCompanion.insert(
        id: _uuid(),
        actorId: Value(actorId),
        action: action,
        entityType: entityType,
        entityId: Value(entityId),
        detailsJson: Value(detailsJson),
        createdAt: DateTime.now().toUtc(),
      ),
    );
  }

  Future<List<AuditLogData>> auditForEntity(
    String entityType,
    String entityId,
  ) {
    return (select(auditLog)
          ..where(
            (a) =>
                a.entityType.equals(entityType) & a.entityId.equals(entityId),
          )
          ..orderBy([(a) => OrderingTerm.desc(a.createdAt)]))
        .get();
  }

  /// Seeds the clearly-labelled DEMO dataset exactly once, when empty.
  Future<void> seedIfEmpty() => seedDemoData(this);

  // -- Phase 2: catalog queries ---------------------------------------------

  /// Paged, filtered product list. [query] matches name/SKU/brand/HSN
  /// (partial, case-insensitive) or an exact normalized barcode.
  /// Returns (items, totalCount).
  Future<({List<Product> items, int total})> queryProducts({
    String query = '',
    String? categoryId,
    String? brandId,
    bool? isActive,
    ProductSort sort = ProductSort.nameAsc,
    int limit = 50,
    int offset = 0,
  }) async {
    Expression<bool> filter(Products p) {
      var expr = const Constant(true) as Expression<bool>;
      if (isActive != null) {
        expr = expr & p.isActive.equals(isActive);
      }
      if (categoryId != null) {
        expr = expr & p.categoryId.equals(categoryId);
      }
      if (brandId != null) {
        expr = expr & p.brandId.equals(brandId);
      }
      final q = query.trim();
      if (q.isNotEmpty) {
        final like = '%$q%';
        final normalized = normalizeBarcode(q);
        final barcodeMatch = p.id.isInQuery(
          selectOnly(productBarcodes)
            ..addColumns([productBarcodes.productId])
            ..where(
              productBarcodes.normalized.equals(normalized) &
                  productBarcodes.isActive.equals(true),
            ),
        );
        expr =
            expr &
            (p.name.like(like) |
                p.sku.like(like) |
                p.brand.like(like) |
                p.hsn.like(like) |
                barcodeMatch);
      }
      return expr;
    }

    OrderingTerm sortTerm(Products p) {
      return switch (sort) {
        ProductSort.nameAsc => OrderingTerm.asc(p.name),
        ProductSort.nameDesc => OrderingTerm.desc(p.name),
        ProductSort.priceAsc => OrderingTerm.asc(p.sellingPricePaise),
        ProductSort.priceDesc => OrderingTerm.desc(p.sellingPricePaise),
        ProductSort.updatedDesc => OrderingTerm.desc(p.updatedAt),
        ProductSort.skuAsc => OrderingTerm.asc(p.sku),
      };
    }

    final countRow =
        await (selectOnly(products)
              ..addColumns([products.id.count()])
              ..where(filter(products)))
            .map((row) => row.read(products.id.count()))
            .getSingle();
    final items =
        await (select(products)
              ..where((p) => filter(p))
              ..orderBy([(p) => sortTerm(p)])
              ..limit(limit, offset: offset))
            .get();
    return (items: items, total: countRow ?? 0);
  }

  Future<int> countProducts({bool? isActive}) async {
    final rows =
        await (selectOnly(products)
              ..addColumns([products.id.count()])
              ..where(
                isActive == null
                    ? const Constant(true)
                    : products.isActive.equals(isActive),
              ))
            .map((row) => row.read(products.id.count()))
            .getSingle();
    return rows ?? 0;
  }

  Future<int> countProductsWithMultipleBarcodes() async {
    final rows = await customSelect(
      'SELECT COUNT(*) AS c FROM ('
      'SELECT product_id FROM product_barcodes '
      'WHERE is_active = 1 GROUP BY product_id HAVING COUNT(*) > 1)',
      readsFrom: {productBarcodes},
    ).get();
    return rows.first.read<int>('c');
  }

  Future<List<Category>> getAllCategories() {
    return (select(
      categories,
    )..orderBy([(c) => OrderingTerm.asc(c.name)])).get();
  }

  Future<List<Brand>> getAllBrands() {
    return (select(brands)..orderBy([(b) => OrderingTerm.asc(b.name)])).get();
  }

  Future<List<TaxProfile>> getAllTaxProfiles() {
    return (select(
      taxProfiles,
    )..orderBy([(t) => OrderingTerm.asc(t.rateBps)])).get();
  }

  Future<List<HsnClassification>> getAllHsn() {
    return (select(
      hsnClassifications,
    )..orderBy([(h) => OrderingTerm.asc(h.code)])).get();
  }

  Future<List<ProductVariant>> variantsForProduct(String productId) {
    return (select(productVariants)
          ..where((v) => v.productId.equals(productId))
          ..orderBy([(v) => OrderingTerm.asc(v.name)]))
        .get();
  }

  Future<List<ProductImage>> imagesForProduct(String productId) {
    return (select(productImages)
          ..where((i) => i.productId.equals(productId))
          ..orderBy([(i) => OrderingTerm.desc(i.isPrimary)]))
        .get();
  }

  Future<List<ScanEvent>> recentScanEvents({int limit = 20}) {
    return (select(scanEvents)
          ..orderBy([(s) => OrderingTerm.desc(s.createdAt)])
          ..limit(limit))
        .get();
  }

  Future<List<ProductBarcode>> getAllBarcodes() {
    return (select(
      productBarcodes,
    )..orderBy([(b) => OrderingTerm.asc(b.barcode)])).get();
  }

  /// SKU registry check: is this normalized SKU free for [ownerId]
  /// (or owned by nobody)? Used by the catalog service before insert.
  Future<bool> isSkuAvailable(
    String storeId,
    String normalizedSku, {
    String? excludeOwnerId,
  }) async {
    final rows =
        await (select(skuRegistry)..where(
              (s) => s.storeId.equals(storeId) & s.sku.equals(normalizedSku),
            ))
            .get();
    if (rows.isEmpty) return true;
    if (excludeOwnerId != null) {
      return rows.every((r) => r.ownerId == excludeOwnerId);
    }
    return false;
  }

  Future<Map<String, int>> productCountByCategory() async {
    final rows = await customSelect(
      'SELECT category_id AS cid, COUNT(*) AS c FROM products '
      'WHERE is_active = 1 GROUP BY category_id',
      readsFrom: {products},
    ).get();
    return {
      for (final r in rows)
        if (r.readNullable<String>('cid') != null)
          r.read<String>('cid'): r.read<int>('c'),
    };
  }

  Future<Map<String, int>> productCountByBrand() async {
    final rows = await customSelect(
      'SELECT brand_id AS bid, COUNT(*) AS c FROM products '
      'WHERE is_active = 1 AND brand_id IS NOT NULL GROUP BY brand_id',
      readsFrom: {products},
    ).get();
    return {for (final r in rows) r.read<String>('bid'): r.read<int>('c')};
  }

  // -- Phase 3: sales queries ------------------------------------------------

  Future<Sale?> saleByIdempotencyKey(String key) {
    return (select(
      sales,
    )..where((s) => s.idempotencyKey.equals(key))).getSingleOrNull();
  }

  Future<Sale?> saleByInvoiceNumber(String number) {
    return (select(
      sales,
    )..where((s) => s.invoiceNumber.equals(number))).getSingleOrNull();
  }

  Future<List<SaleItem>> saleItemsForSale(String saleId) {
    return (select(saleItems)
          ..where((i) => i.saleId.equals(saleId))
          ..orderBy([(i) => OrderingTerm.asc(i.productName)]))
        .get();
  }

  Future<List<Payment>> paymentsForSale(String saleId) {
    return (select(payments)
          ..where((p) => p.saleId.equals(saleId))
          ..orderBy([(p) => OrderingTerm.asc(p.createdAt)]))
        .get();
  }

  /// Current stock of one product in milli-units, from the ledger.
  Future<int> stockBalanceMilli(String productId) async {
    final row =
        await (selectOnly(stockMovements)
              ..addColumns([stockMovements.quantityDeltaMilli.sum()])
              ..where(stockMovements.productId.equals(productId)))
            .map((r) => r.read(stockMovements.quantityDeltaMilli.sum()))
            .getSingleOrNull();
    return row ?? 0;
  }

  /// Stock movements written by one sale (referenceType='sale',
  /// referenceId=`sale id`), oldest first. The ledger is the proof that
  /// the sale actually deducted stock.
  Future<List<StockMovement>> stockMovementsForSale(String saleId) {
    return (select(stockMovements)
          ..where(
            (m) =>
                m.referenceType.equals('sale') & m.referenceId.equals(saleId),
          )
          ..orderBy([(m) => OrderingTerm.asc(m.createdAt)]))
        .get();
  }

  /// Payment methods used by each sale id, one query for a list of sales.
  /// Returns saleId -> methods in payment order (duplicates removed).
  Future<Map<String, List<String>>> paymentMethodsBySale(
    Iterable<String> saleIds,
  ) async {
    final ids = saleIds.toList();
    if (ids.isEmpty) return {};
    final rows =
        await (select(payments)
              ..where((p) => p.saleId.isIn(ids))
              ..orderBy([(p) => OrderingTerm.asc(p.createdAt)]))
            .get();
    final map = <String, List<String>>{};
    for (final row in rows) {
      final methods = map.putIfAbsent(row.saleId, () => []);
      if (!methods.contains(row.method)) methods.add(row.method);
    }
    return map;
  }

  /// Recent sales, newest first, with optional filters. [from]/[to] are
  /// UTC instants (the caller converts local-day boundaries). [method]
  /// filters to sales that have at least one payment of that method.
  Future<({List<Sale> items, int total})> recentSales({
    int limit = 50,
    int offset = 0,
    String query = '',
    DateTime? from,
    DateTime? to,
    String? method,
  }) async {
    Expression<bool> filter(Sales s) {
      var expr = const Constant(true) as Expression<bool>;
      final q = query.trim();
      if (q.isNotEmpty) {
        final like = '%$q%';
        expr = expr & (s.invoiceNumber.like(like) | s.customerName.like(like));
      }
      if (from != null) {
        expr = expr & s.createdAt.isBiggerOrEqualValue(from);
      }
      if (to != null) {
        expr = expr & s.createdAt.isSmallerThanValue(to);
      }
      if (method != null) {
        expr =
            expr &
            s.id.isInQuery(
              selectOnly(payments)
                ..addColumns([payments.saleId])
                ..where(payments.method.equals(method)),
            );
      }
      return expr;
    }

    final total =
        await (selectOnly(sales)
              ..addColumns([sales.id.count()])
              ..where(filter(sales)))
            .map((row) => row.read(sales.id.count()))
            .getSingle();
    final items =
        await (select(sales)
              ..where((s) => filter(s))
              ..orderBy([(s) => OrderingTerm.desc(s.createdAt)])
              ..limit(limit, offset: offset))
            .get();
    return (items: items, total: total ?? 0);
  }

  /// Aggregate sales figures for [start]..[end] (UTC instants). Payment
  /// totals are summed per method over payments whose sale falls in range.
  Future<DailySalesSummary> dailySalesSummary(
    DateTime start,
    DateTime end,
  ) async {
    final row =
        await (selectOnly(sales)
              ..addColumns([
                sales.id.count(),
                sales.grandTotalPaise.sum(),
                sales.itemDiscountPaise.sum(),
                sales.billDiscountPaise.sum(),
                sales.totalTaxPaise.sum(),
              ])
              ..where(
                sales.createdAt.isBiggerOrEqualValue(start) &
                    sales.createdAt.isSmallerThanValue(end),
              ))
            .map(
              (r) => (
                count: r.read(sales.id.count()) ?? 0,
                grandTotal: r.read(sales.grandTotalPaise.sum()) ?? 0,
                itemDiscount: r.read(sales.itemDiscountPaise.sum()) ?? 0,
                billDiscount: r.read(sales.billDiscountPaise.sum()) ?? 0,
                totalTax: r.read(sales.totalTaxPaise.sum()) ?? 0,
              ),
            )
            .getSingle();
    final methodRows = await customSelect(
      'SELECT p.method AS m, COALESCE(SUM(p.amount_paise), 0) AS amt '
      'FROM payments p JOIN sales s ON s.id = p.sale_id '
      'WHERE s.created_at >= ? AND s.created_at < ? GROUP BY p.method',
      variables: [Variable.withDateTime(start), Variable.withDateTime(end)],
      readsFrom: {payments, sales},
    ).get();
    final byMethod = {
      for (final r in methodRows) r.read<String>('m'): r.read<int>('amt'),
    };
    final itemsRow = await customSelect(
      'SELECT COALESCE(SUM(i.quantity_milli), 0) AS qty '
      'FROM sale_items i JOIN sales s ON s.id = i.sale_id '
      'WHERE s.created_at >= ? AND s.created_at < ?',
      variables: [Variable.withDateTime(start), Variable.withDateTime(end)],
      readsFrom: {saleItems, sales},
    ).getSingle();
    return DailySalesSummary(
      saleCount: row.count,
      grandTotalPaise: row.grandTotal,
      itemDiscountPaise: row.itemDiscount,
      billDiscountPaise: row.billDiscount,
      totalTaxPaise: row.totalTax,
      cashPaise: byMethod['cash'] ?? 0,
      upiPaise: byMethod['upi'] ?? 0,
      cardPaise: byMethod['card'] ?? 0,
      itemsSoldMilli: itemsRow.read<int>('qty'),
    );
  }
}

/// Aggregate figures for one day (or any UTC range). All values paise
/// except [itemsSoldMilli] (milli-units: 1000 = 1 unit).
class DailySalesSummary {
  final int saleCount;
  final int grandTotalPaise;
  final int itemDiscountPaise;
  final int billDiscountPaise;
  final int totalTaxPaise;
  final int cashPaise;
  final int upiPaise;
  final int cardPaise;
  final int itemsSoldMilli;

  const DailySalesSummary({
    required this.saleCount,
    required this.grandTotalPaise,
    required this.itemDiscountPaise,
    required this.billDiscountPaise,
    required this.totalTaxPaise,
    required this.cashPaise,
    required this.upiPaise,
    required this.cardPaise,
    required this.itemsSoldMilli,
  });

  const DailySalesSummary.empty()
    : saleCount = 0,
      grandTotalPaise = 0,
      itemDiscountPaise = 0,
      billDiscountPaise = 0,
      totalTaxPaise = 0,
      cashPaise = 0,
      upiPaise = 0,
      cardPaise = 0,
      itemsSoldMilli = 0;
}

enum ProductSort { nameAsc, nameDesc, priceAsc, priceDesc, updatedDesc, skuAsc }

LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    // Single source of truth for the data location (see DataDirectory):
    // portable launcher override, portable .runtime layout, or the
    // standard documents directory. Never silently switches databases.
    final resolved = await DataDirectory.resolve();
    await DataDirectory.ensureDirectories(resolved.base);
    final file = DataDirectory.databaseFile(resolved.base);
    // Visible in `flutter run` output and `flutter logs` so support can
    // always tell which database the app is using.
    // ignore: avoid_print
    print(
      'ROVENTIS RETAIL data directory '
      '(${resolved.modeLabel}): ${resolved.base.path}',
    );
    return NativeDatabase(file);
  });
}

String _uuid() => const Uuid().v4();
