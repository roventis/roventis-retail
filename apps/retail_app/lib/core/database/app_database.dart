import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'seed.dart';

part 'app_database.g.dart';

// ---------------------------------------------------------------------------
// Tables — Phase 1 schema v1. See docs/database/DATABASE_DESIGN.md.
// Money: INTEGER paise. Ids: UUID text. Timestamps: DateTime (UTC).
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
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
    {storeId, name},
  ];
}

class Products extends Table {
  TextColumn get id => text()();
  TextColumn get storeId => text().references(Stores, #id)();
  TextColumn get categoryId => text().nullable().references(Categories, #id)();
  TextColumn get name => text()();
  TextColumn get sku => text()();
  TextColumn get description => text().nullable()();
  TextColumn get brand => text().nullable()();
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

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
    {storeId, sku},
  ];
}

class ProductBarcodes extends Table {
  TextColumn get id => text()();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get barcode => text().unique()();
  BoolColumn get isPrimary => boolean().withDefault(const Constant(false))();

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
// Database
// ---------------------------------------------------------------------------

@DriftDatabase(
  tables: [
    Stores,
    Users,
    Categories,
    Products,
    ProductBarcodes,
    TaxProfiles,
    StockMovements,
    Settings,
    AuditLog,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());

  /// In-memory database for tests.
  AppDatabase.memory() : super(NativeDatabase.memory());

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (Migrator m) async {
      await m.createAll();
    },
    beforeOpen: (details) async {
      // Per-connection integrity settings (sqlite-development skill):
      // foreign keys ON, WAL journal, busy timeout for concurrent writers.
      await customStatement('PRAGMA foreign_keys = ON');
      await customStatement('PRAGMA journal_mode = WAL');
      await customStatement('PRAGMA busy_timeout = 5000');
    },
  );

  // -- Queries used by Phase 1 features -----------------------------------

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

  Future<Product?> findProductByBarcode(String barcode) async {
    final rows = await (select(
      productBarcodes,
    )..where((b) => b.barcode.equals(barcode.trim()))).get();
    if (rows.isEmpty) return null;
    return (select(
      products,
    )..where((pr) => pr.id.equals(rows.first.productId))).getSingleOrNull();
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

  /// Seeds the clearly-labelled DEMO dataset exactly once, when empty.
  Future<void> seedIfEmpty() => seedDemoData(this);
}

LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final dir = await getApplicationDocumentsDirectory();
    final file = File(p.join(dir.path, 'roventis_retail.db'));
    return NativeDatabase(file);
  });
}

String _uuid() => const Uuid().v4();
