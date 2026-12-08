import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/catalog/sku.dart';
import '../../core/catalog/validation.dart';
import '../../core/database/app_database.dart';
import 'catalog_service.dart';

const _uuid = Uuid();

/// Categories, brands, HSN classifications and tax profiles.
/// All writes are transactional and audited. Categories and brands are
/// never hard-deleted: archiving is the safe path, and a category with
/// products cannot be archived.
class TaxonomyService {
  final AppDatabase db;
  TaxonomyService(this.db);

  Future<String> _storeId() async {
    final store = await db.getStore();
    if (store == null) throw const CatalogException('No store is set up yet.');
    return store.id;
  }

  // -- Categories -------------------------------------------------------------

  Future<String> createCategory({
    required String name,
    String? parentId,
    String? description,
    String? icon,
  }) async {
    final storeId = await _storeId();
    final id = _uuid.v4();
    final errors = validateCategory(
      name: name,
      parentId: parentId,
      categoryId: id,
    );
    if (errors.isNotEmpty) throw CatalogException(errors.join(' '));
    await _assertCategoryUsable(parentId, storeId);
    await _assertUniqueCategoryName(storeId, name);
    final now = DateTime.now().toUtc();
    await db.transaction(() async {
      await db
          .into(db.categories)
          .insert(
            CategoriesCompanion.insert(
              id: id,
              storeId: storeId,
              name: name.trim(),
              parentId: Value(parentId),
              description: Value(description?.trim()),
              icon: Value(icon),
              updatedAt: Value(now),
            ),
          );
      await db.recordAudit(
        action: 'category_created',
        entityType: 'category',
        entityId: id,
        detailsJson: jsonEncode({'name': name.trim()}),
      );
    });
    return id;
  }

  Future<void> updateCategory({
    required String id,
    required String name,
    String? parentId,
    String? description,
    String? icon,
  }) async {
    final storeId = await _storeId();
    final existing = await (db.select(
      db.categories,
    )..where((c) => c.id.equals(id))).getSingleOrNull();
    if (existing == null) throw const CatalogException('Category not found.');
    // Circular check: walk up from the proposed parent; reaching this
    // category means the parent is one of its own descendants.
    final createsCycle = parentId != null && await _isAncestorOf(id, parentId);
    final errors = validateCategory(
      name: name,
      parentId: parentId,
      categoryId: id,
      parentCreatesCycle: createsCycle,
    );
    if (errors.isNotEmpty) throw CatalogException(errors.join(' '));
    await _assertCategoryUsable(parentId, storeId);
    await _assertUniqueCategoryName(storeId, name, excludeId: id);
    await db.transaction(() async {
      await (db.update(db.categories)..where((c) => c.id.equals(id))).write(
        CategoriesCompanion(
          name: Value(name.trim()),
          parentId: Value(parentId),
          description: Value(description?.trim()),
          icon: Value(icon),
          updatedAt: Value(DateTime.now().toUtc()),
        ),
      );
      await db.recordAudit(
        action: 'category_updated',
        entityType: 'category',
        entityId: id,
        detailsJson: jsonEncode({'name': name.trim()}),
      );
    });
  }

  /// True when [ancestorId] is an ancestor of [nodeId] (or the node
  /// itself). Walks up the parent chain with a cycle guard.
  Future<bool> _isAncestorOf(String ancestorId, String nodeId) async {
    var current = nodeId;
    final seen = <String>{};
    while (true) {
      if (current == ancestorId) return true;
      if (!seen.add(current)) return false; // cycle guard
      final row = await (db.select(
        db.categories,
      )..where((c) => c.id.equals(current))).getSingleOrNull();
      final parent = row?.parentId;
      if (parent == null) return false;
      current = parent;
    }
  }

  Future<void> archiveCategory(String id) async {
    final products = await (db.select(
      db.products,
    )..where((p) => p.categoryId.equals(id) & p.isActive.equals(true))).get();
    if (products.isNotEmpty) {
      throw CatalogException(
        'Category has ${products.length} active product(s). '
        'Move or archive the products first.',
      );
    }
    final children = await (db.select(
      db.categories,
    )..where((c) => c.parentId.equals(id) & c.isActive.equals(true))).get();
    if (children.isNotEmpty) {
      throw CatalogException(
        'Category has ${children.length} active sub-categorie(s). '
        'Archive them first.',
      );
    }
    await db.transaction(() async {
      await (db.update(db.categories)..where((c) => c.id.equals(id))).write(
        CategoriesCompanion(
          isActive: const Value(false),
          updatedAt: Value(DateTime.now().toUtc()),
        ),
      );
      await db.recordAudit(
        action: 'category_archived',
        entityType: 'category',
        entityId: id,
      );
    });
  }

  Future<void> restoreCategory(String id) async {
    await db.transaction(() async {
      await (db.update(db.categories)..where((c) => c.id.equals(id))).write(
        CategoriesCompanion(
          isActive: const Value(true),
          updatedAt: Value(DateTime.now().toUtc()),
        ),
      );
      await db.recordAudit(
        action: 'category_restored',
        entityType: 'category',
        entityId: id,
      );
    });
  }

  Future<void> _assertCategoryUsable(String? parentId, String storeId) async {
    if (parentId == null) return;
    final parent = await (db.select(
      db.categories,
    )..where((c) => c.id.equals(parentId))).getSingleOrNull();
    if (parent == null) {
      throw const CatalogException(
        'The selected parent category does not exist.',
      );
    }
    if (!parent.isActive) {
      throw const CatalogException('The selected parent category is archived.');
    }
    if (parent.storeId != storeId) {
      throw const CatalogException('Parent category belongs to another store.');
    }
  }

  Future<void> _assertUniqueCategoryName(
    String storeId,
    String name, {
    String? excludeId,
  }) async {
    final clash =
        await (db.select(db.categories)..where(
              (c) => c.storeId.equals(storeId) & c.name.equals(name.trim()),
            ))
            .getSingleOrNull();
    if (clash != null && clash.id != excludeId) {
      throw CatalogException(
        'A category named "${name.trim()}" already exists.',
      );
    }
  }

  // -- Brands -----------------------------------------------------------------

  Future<String> createBrand({
    required String name,
    String? description,
  }) async {
    final storeId = await _storeId();
    final errors = validateBrand(name: name);
    if (errors.isNotEmpty) throw CatalogException(errors.join(' '));
    final normalized = normalizeBrandName(name);
    final clash =
        await (db.select(db.brands)..where(
              (b) =>
                  b.storeId.equals(storeId) &
                  b.normalizedName.equals(normalized),
            ))
            .getSingleOrNull();
    if (clash != null) {
      throw CatalogException('A brand named "${clash.name}" already exists.');
    }
    final id = _uuid.v4();
    final now = DateTime.now().toUtc();
    await db.transaction(() async {
      await db
          .into(db.brands)
          .insert(
            BrandsCompanion.insert(
              id: id,
              storeId: storeId,
              name: name.trim(),
              normalizedName: normalized,
              description: Value(description?.trim()),
              createdAt: now,
            ),
          );
      await db.recordAudit(
        action: 'brand_created',
        entityType: 'brand',
        entityId: id,
        detailsJson: jsonEncode({'name': name.trim()}),
      );
    });
    return id;
  }

  Future<void> updateBrand({
    required String id,
    required String name,
    String? description,
  }) async {
    final storeId = await _storeId();
    final errors = validateBrand(name: name);
    if (errors.isNotEmpty) throw CatalogException(errors.join(' '));
    final normalized = normalizeBrandName(name);
    final clash =
        await (db.select(db.brands)..where(
              (b) =>
                  b.storeId.equals(storeId) &
                  b.normalizedName.equals(normalized),
            ))
            .getSingleOrNull();
    if (clash != null && clash.id != id) {
      throw CatalogException('A brand named "${clash.name}" already exists.');
    }
    await db.transaction(() async {
      await (db.update(db.brands)..where((b) => b.id.equals(id))).write(
        BrandsCompanion(
          name: Value(name.trim()),
          normalizedName: Value(normalized),
          description: Value(description?.trim()),
          updatedAt: Value(DateTime.now().toUtc()),
        ),
      );
      // Keep the products.brand display cache in sync.
      await (db.update(db.products)..where((p) => p.brandId.equals(id))).write(
        ProductsCompanion(brand: Value(name.trim())),
      );
      await db.recordAudit(
        action: 'brand_updated',
        entityType: 'brand',
        entityId: id,
        detailsJson: jsonEncode({'name': name.trim()}),
      );
    });
  }

  Future<void> archiveBrand(String id) async {
    final products = await (db.select(
      db.products,
    )..where((p) => p.brandId.equals(id) & p.isActive.equals(true))).get();
    if (products.isNotEmpty) {
      throw CatalogException(
        'Brand is used by ${products.length} active product(s). '
        'Reassign or archive the products first.',
      );
    }
    await _setBrandActive(id, false, 'brand_archived');
  }

  Future<void> restoreBrand(String id) async {
    await _setBrandActive(id, true, 'brand_restored');
  }

  Future<void> _setBrandActive(String id, bool active, String action) async {
    await db.transaction(() async {
      await (db.update(db.brands)..where((b) => b.id.equals(id))).write(
        BrandsCompanion(
          isActive: Value(active),
          updatedAt: Value(DateTime.now().toUtc()),
        ),
      );
      await db.recordAudit(action: action, entityType: 'brand', entityId: id);
    });
  }

  // -- HSN classifications ------------------------------------------------------

  Future<String> createHsn({
    required String code,
    String? description,
    String type = 'HSN',
    String? notes,
  }) async {
    final storeId = await _storeId();
    final errors = validateHsnCode(code);
    if (errors.isNotEmpty) throw CatalogException(errors.join(' '));
    final trimmed = code.trim();
    final clash =
        await (db.select(
              db.hsnClassifications,
            )..where((h) => h.storeId.equals(storeId) & h.code.equals(trimmed)))
            .getSingleOrNull();
    if (clash != null) {
      throw CatalogException('HSN/SAC code $trimmed is already registered.');
    }
    final id = _uuid.v4();
    final now = DateTime.now().toUtc();
    await db.transaction(() async {
      await db
          .into(db.hsnClassifications)
          .insert(
            HsnClassificationsCompanion.insert(
              id: id,
              storeId: storeId,
              code: trimmed,
              description: Value(description?.trim()),
              type: Value(type),
              notes: Value(notes?.trim()),
              createdAt: now,
            ),
          );
      await db.recordAudit(
        action: 'hsn_created',
        entityType: 'hsn',
        entityId: id,
        detailsJson: jsonEncode({'code': trimmed, 'type': type}),
      );
    });
    return id;
  }

  Future<void> updateHsn({
    required String id,
    required String code,
    String? description,
    String type = 'HSN',
    String? notes,
  }) async {
    final storeId = await _storeId();
    final errors = validateHsnCode(code);
    if (errors.isNotEmpty) throw CatalogException(errors.join(' '));
    final trimmed = code.trim();
    final clash =
        await (db.select(
              db.hsnClassifications,
            )..where((h) => h.storeId.equals(storeId) & h.code.equals(trimmed)))
            .getSingleOrNull();
    if (clash != null && clash.id != id) {
      throw CatalogException('HSN/SAC code $trimmed is already registered.');
    }
    await db.transaction(() async {
      await (db.update(
        db.hsnClassifications,
      )..where((h) => h.id.equals(id))).write(
        HsnClassificationsCompanion(
          code: Value(trimmed),
          description: Value(description?.trim()),
          type: Value(type),
          notes: Value(notes?.trim()),
          updatedAt: Value(DateTime.now().toUtc()),
        ),
      );
      await db.recordAudit(
        action: 'hsn_updated',
        entityType: 'hsn',
        entityId: id,
        detailsJson: jsonEncode({'code': trimmed}),
      );
    });
  }

  Future<void> archiveHsn(String id) async {
    final products =
        await (db.select(db.products)..where(
              (p) => p.hsnClassificationId.equals(id) & p.isActive.equals(true),
            ))
            .get();
    if (products.isNotEmpty) {
      throw CatalogException(
        'HSN code is used by ${products.length} active product(s).',
      );
    }
    await _setHsnActive(id, false, 'hsn_archived');
  }

  Future<void> restoreHsn(String id) async {
    await _setHsnActive(id, true, 'hsn_restored');
  }

  Future<void> _setHsnActive(String id, bool active, String action) async {
    await db.transaction(() async {
      await (db.update(
        db.hsnClassifications,
      )..where((h) => h.id.equals(id))).write(
        HsnClassificationsCompanion(
          isActive: Value(active),
          updatedAt: Value(DateTime.now().toUtc()),
        ),
      );
      await db.recordAudit(action: action, entityType: 'hsn', entityId: id);
    });
  }

  // -- Tax profiles -------------------------------------------------------------

  Future<String> createTaxProfile({
    required String name,
    required int rateBps,
    required int cgstBps,
    required int sgstBps,
    required int igstBps,
    required bool isInclusive,
    required DateTime effectiveFrom,
    DateTime? effectiveTo,
  }) async {
    final errors = validateTaxProfile(
      name: name,
      rateBps: rateBps,
      cgstBps: cgstBps,
      sgstBps: sgstBps,
      igstBps: igstBps,
      effectiveFrom: effectiveFrom,
      effectiveTo: effectiveTo,
    );
    if (errors.isNotEmpty) throw CatalogException(errors.join(' '));
    final id = _uuid.v4();
    await db.transaction(() async {
      await db
          .into(db.taxProfiles)
          .insert(
            TaxProfilesCompanion.insert(
              id: id,
              name: name.trim(),
              rateBps: rateBps,
              cgstBps: cgstBps,
              sgstBps: sgstBps,
              igstBps: igstBps,
              isInclusive: Value(isInclusive),
              effectiveFrom: effectiveFrom,
              effectiveTo: Value(effectiveTo),
            ),
          );
      await db.recordAudit(
        action: 'tax_profile_created',
        entityType: 'tax_profile',
        entityId: id,
        detailsJson: jsonEncode({'name': name.trim(), 'rateBps': rateBps}),
      );
    });
    return id;
  }

  Future<void> updateTaxProfile({
    required String id,
    required String name,
    required int rateBps,
    required int cgstBps,
    required int sgstBps,
    required int igstBps,
    required bool isInclusive,
    required DateTime effectiveFrom,
    DateTime? effectiveTo,
  }) async {
    final errors = validateTaxProfile(
      name: name,
      rateBps: rateBps,
      cgstBps: cgstBps,
      sgstBps: sgstBps,
      igstBps: igstBps,
      effectiveFrom: effectiveFrom,
      effectiveTo: effectiveTo,
    );
    if (errors.isNotEmpty) throw CatalogException(errors.join(' '));
    await db.transaction(() async {
      await (db.update(db.taxProfiles)..where((t) => t.id.equals(id))).write(
        TaxProfilesCompanion(
          name: Value(name.trim()),
          rateBps: Value(rateBps),
          cgstBps: Value(cgstBps),
          sgstBps: Value(sgstBps),
          igstBps: Value(igstBps),
          isInclusive: Value(isInclusive),
          effectiveFrom: Value(effectiveFrom),
          effectiveTo: Value(effectiveTo),
          updatedAt: Value(DateTime.now().toUtc()),
        ),
      );
      await db.recordAudit(
        action: 'tax_profile_updated',
        entityType: 'tax_profile',
        entityId: id,
        detailsJson: jsonEncode({'name': name.trim(), 'rateBps': rateBps}),
      );
    });
  }

  Future<void> archiveTaxProfile(String id) async {
    final products = await (db.select(
      db.products,
    )..where((p) => p.taxProfileId.equals(id) & p.isActive.equals(true))).get();
    if (products.isNotEmpty) {
      throw CatalogException(
        'Tax profile is used by ${products.length} active product(s).',
      );
    }
    await db.transaction(() async {
      await (db.update(db.taxProfiles)..where((t) => t.id.equals(id))).write(
        TaxProfilesCompanion(
          isActive: const Value(false),
          updatedAt: Value(DateTime.now().toUtc()),
        ),
      );
      await db.recordAudit(
        action: 'tax_profile_archived',
        entityType: 'tax_profile',
        entityId: id,
      );
    });
  }

  Future<void> restoreTaxProfile(String id) async {
    await db.transaction(() async {
      await (db.update(db.taxProfiles)..where((t) => t.id.equals(id))).write(
        TaxProfilesCompanion(
          isActive: const Value(true),
          updatedAt: Value(DateTime.now().toUtc()),
        ),
      );
      await db.recordAudit(
        action: 'tax_profile_restored',
        entityType: 'tax_profile',
        entityId: id,
      );
    });
  }
}
