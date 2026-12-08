import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/barcode/barcode.dart';
import '../../core/catalog/sku.dart';
import '../../core/catalog/validation.dart';
import '../../core/database/app_database.dart';

/// Thrown by catalog services when a business rule fails. The [message] is
/// safe to show to the user.
class CatalogException implements Exception {
  final String message;
  const CatalogException(this.message);

  @override
  String toString() => message;
}

const _uuid = Uuid();

/// Input for creating/updating a product. Money is integer paise.
class ProductInput {
  final String name;
  final String description;
  final String sku;
  final String? brandId;
  final String? categoryId;
  final String productType; // simple | variable
  final String unit;
  final int purchaseCostPaise;
  final int sellingPricePaise;
  final int mrpPaise;
  final String? taxProfileId;
  final String? hsn;
  final String? hsnClassificationId;
  final int reorderLevel;

  /// Barcodes to attach on create (first becomes primary). Ignored on update
  /// — barcodes are managed through [BarcodeService].
  final List<String> barcodes;

  const ProductInput({
    required this.name,
    this.description = '',
    required this.sku,
    this.brandId,
    this.categoryId,
    this.productType = 'simple',
    this.unit = 'pcs',
    required this.purchaseCostPaise,
    required this.sellingPricePaise,
    required this.mrpPaise,
    this.taxProfileId,
    this.hsn,
    this.hsnClassificationId,
    this.reorderLevel = 0,
    this.barcodes = const [],
  });
}

class VariantInput {
  final String name;
  final String sku;
  final List<VariantAttribute> attributes;
  final int purchaseCostPaise;
  final int sellingPricePaise;
  final int mrpPaise;
  final String? barcode;

  const VariantInput({
    required this.name,
    required this.sku,
    this.attributes = const [],
    this.purchaseCostPaise = 0,
    required this.sellingPricePaise,
    this.mrpPaise = 0,
    this.barcode,
  });
}

/// Product + variant business logic. All writes run inside a single
/// database transaction and record an audit event.
class CatalogService {
  final AppDatabase db;
  CatalogService(this.db);

  Future<String> _storeId() async {
    final store = await db.getStore();
    if (store == null) throw const CatalogException('No store is set up yet.');
    return store.id;
  }

  Future<String> createProduct(ProductInput input) async {
    final storeId = await _storeId();
    final normalizedSku = normalizeSku(input.sku);
    final errors = await _validateProductInput(input, storeId: storeId);
    if (errors.isNotEmpty) throw CatalogException(errors.join(' '));
    if (!await db.isSkuAvailable(storeId, normalizedSku)) {
      throw CatalogException(
        'SKU ${input.sku.trim()} is already used by another product or variant.',
      );
    }
    // Barcode pre-checks (format + duplicates, in-file and in-DB).
    final seen = <String>{};
    for (final raw in input.barcodes) {
      final err = validateBarcode(raw);
      if (err != null) throw CatalogException('Barcode "$raw": $err');
      final normalized = normalizeBarcode(raw);
      if (!seen.add(normalized)) {
        throw CatalogException('Barcode "$raw" is listed twice.');
      }
      final clash =
          await (db.select(db.productBarcodes)..where(
                (b) =>
                    b.normalized.equals(normalized) & b.isActive.equals(true),
              ))
              .getSingleOrNull();
      if (clash != null) {
        throw CatalogException('Barcode "$raw" is already registered.');
      }
    }

    final now = DateTime.now().toUtc();
    final productId = _uuid.v4();
    await db.transaction(() async {
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              id: productId,
              storeId: storeId,
              categoryId: Value(input.categoryId),
              name: input.name.trim(),
              sku: input.sku.trim(),
              description: Value(
                input.description.trim().isEmpty
                    ? null
                    : input.description.trim(),
              ),
              brand: Value(await _brandDisplayName(input.brandId)),
              brandId: Value(input.brandId),
              unit: Value(input.unit),
              purchaseCostPaise: input.purchaseCostPaise,
              sellingPricePaise: input.sellingPricePaise,
              mrpPaise: input.mrpPaise,
              taxProfileId: Value(input.taxProfileId),
              hsn: Value(
                input.hsn?.trim().isEmpty ?? true ? null : input.hsn!.trim(),
              ),
              hsnClassificationId: Value(input.hsnClassificationId),
              reorderLevel: Value(input.reorderLevel),
              productType: Value(input.productType),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await db
          .into(db.skuRegistry)
          .insert(
            SkuRegistryCompanion.insert(
              id: _uuid.v4(),
              storeId: storeId,
              sku: normalizedSku,
              ownerType: 'product',
              ownerId: productId,
              createdAt: now,
            ),
          );
      var first = true;
      for (final raw in input.barcodes) {
        await db
            .into(db.productBarcodes)
            .insert(
              ProductBarcodesCompanion.insert(
                id: _uuid.v4(),
                productId: productId,
                barcode: raw.trim(),
                isPrimary: Value(first),
                normalized: Value(normalizeBarcode(raw)),
                format: Value(detectBarcodeFormat(raw).name),
                createdAt: Value(now),
              ),
            );
        first = false;
      }
      await db.recordAudit(
        action: 'product_created',
        entityType: 'product',
        entityId: productId,
        detailsJson: jsonEncode({
          'name': input.name.trim(),
          'sku': input.sku.trim(),
        }),
      );
    });
    return productId;
  }

  Future<void> updateProduct(String productId, ProductInput input) async {
    final storeId = await _storeId();
    final existing = await (db.select(
      db.products,
    )..where((p) => p.id.equals(productId))).getSingleOrNull();
    if (existing == null) {
      throw const CatalogException('Product not found.');
    }
    final errors = await _validateProductInput(input, storeId: storeId);
    if (errors.isNotEmpty) throw CatalogException(errors.join(' '));
    final normalizedSku = normalizeSku(input.sku);
    if (normalizeSku(existing.sku) != normalizedSku) {
      if (!await db.isSkuAvailable(
        storeId,
        normalizedSku,
        excludeOwnerId: productId,
      )) {
        throw CatalogException(
          'SKU ${input.sku.trim()} is already used by another product or variant.',
        );
      }
    }
    final now = DateTime.now().toUtc();
    await db.transaction(() async {
      if (normalizeSku(existing.sku) != normalizedSku) {
        await (db.update(db.skuRegistry)..where(
              (s) =>
                  s.ownerId.equals(productId) & s.ownerType.equals('product'),
            ))
            .write(SkuRegistryCompanion(sku: Value(normalizedSku)));
      }
      await (db.update(
        db.products,
      )..where((p) => p.id.equals(productId))).write(
        ProductsCompanion(
          name: Value(input.name.trim()),
          description: Value(
            input.description.trim().isEmpty ? null : input.description.trim(),
          ),
          sku: Value(input.sku.trim()),
          brand: Value(await _brandDisplayName(input.brandId)),
          brandId: Value(input.brandId),
          categoryId: Value(input.categoryId),
          productType: Value(input.productType),
          unit: Value(input.unit),
          purchaseCostPaise: Value(input.purchaseCostPaise),
          sellingPricePaise: Value(input.sellingPricePaise),
          mrpPaise: Value(input.mrpPaise),
          taxProfileId: Value(input.taxProfileId),
          hsn: Value(
            input.hsn?.trim().isEmpty ?? true ? null : input.hsn!.trim(),
          ),
          hsnClassificationId: Value(input.hsnClassificationId),
          reorderLevel: Value(input.reorderLevel),
          updatedAt: Value(now),
        ),
      );
      await db.recordAudit(
        action: 'product_updated',
        entityType: 'product',
        entityId: productId,
        detailsJson: jsonEncode({
          'name': input.name.trim(),
          'sku': input.sku.trim(),
        }),
      );
    });
  }

  Future<void> archiveProduct(String productId) async {
    await _setProductActive(productId, false, 'product_archived');
  }

  Future<void> restoreProduct(String productId) async {
    await _setProductActive(productId, true, 'product_restored');
  }

  Future<void> archiveProducts(List<String> productIds) async {
    await db.transaction(() async {
      for (final id in productIds) {
        await _setProductActive(
          id,
          false,
          'product_archived',
          inTransaction: true,
        );
      }
      await db.recordAudit(
        action: 'products_bulk_archived',
        entityType: 'product',
        detailsJson: jsonEncode({'count': productIds.length}),
      );
    });
  }

  Future<void> _setProductActive(
    String productId,
    bool active,
    String auditAction, {
    bool inTransaction = false,
  }) async {
    Future<void> run() async {
      await (db.update(
        db.products,
      )..where((p) => p.id.equals(productId))).write(
        ProductsCompanion(
          isActive: Value(active),
          updatedAt: Value(DateTime.now().toUtc()),
        ),
      );
      await db.recordAudit(
        action: auditAction,
        entityType: 'product',
        entityId: productId,
      );
    }

    if (inTransaction) {
      await run();
    } else {
      await db.transaction(run);
    }
  }

  /// Next free sequence number for generated SKUs of a category prefix.
  /// Counts existing registry SKUs matching `RRT-<PREFIX>-NNNNNN`.
  Future<int> nextSkuSequence(String storeId, String categoryCode) async {
    final prefix = generateSku(
      categoryCode: categoryCode,
      sequence: 0,
    ).split('-').sublist(0, 2).join('-');
    final rows = await (db.select(
      db.skuRegistry,
    )..where((s) => s.storeId.equals(storeId) & s.sku.like('$prefix-%'))).get();
    var maxSeq = 0;
    for (final row in rows) {
      final seq = int.tryParse(row.sku.split('-').last);
      if (seq != null && seq > maxSeq) maxSeq = seq;
    }
    return maxSeq + 1;
  }

  Future<List<String>> _validateProductInput(
    ProductInput input, {
    required String storeId,
  }) async {
    var categoryExists = true;
    var categoryIsActive = true;
    if (input.categoryId != null) {
      final cat = await (db.select(
        db.categories,
      )..where((c) => c.id.equals(input.categoryId!))).getSingleOrNull();
      categoryExists = cat != null;
      categoryIsActive = cat?.isActive ?? false;
    }
    var taxExists = true;
    if (input.taxProfileId != null) {
      final tax = await (db.select(
        db.taxProfiles,
      )..where((t) => t.id.equals(input.taxProfileId!))).getSingleOrNull();
      taxExists = tax != null;
    }
    var brandExists = true;
    if (input.brandId != null) {
      final brand = await (db.select(
        db.brands,
      )..where((b) => b.id.equals(input.brandId!))).getSingleOrNull();
      brandExists = brand != null;
    }
    return validateProduct(
      name: input.name,
      sku: input.sku,
      purchaseCostPaise: input.purchaseCostPaise,
      sellingPricePaise: input.sellingPricePaise,
      mrpPaise: input.mrpPaise,
      reorderLevel: input.reorderLevel,
      unit: input.unit,
      hsn: input.hsn,
      taxProfileExists: taxExists,
      categoryExists: categoryExists,
      categoryIsActive: categoryIsActive,
      brandExists: brandExists,
    );
  }

  Future<String?> _brandDisplayName(String? brandId) async {
    if (brandId == null) return null;
    final brand = await (db.select(
      db.brands,
    )..where((b) => b.id.equals(brandId))).getSingleOrNull();
    return brand?.name;
  }

  // -- Variants ---------------------------------------------------------------

  Future<String> createVariant(String productId, VariantInput input) async {
    final storeId = await _storeId();
    final product = await (db.select(
      db.products,
    )..where((p) => p.id.equals(productId))).getSingleOrNull();
    if (product == null) throw const CatalogException('Product not found.');
    final errors = validateVariant(
      name: input.name,
      sku: input.sku,
      sellingPricePaise: input.sellingPricePaise,
      purchaseCostPaise: input.purchaseCostPaise,
      mrpPaise: input.mrpPaise,
      attributes: input.attributes,
    );
    if (errors.isNotEmpty) throw CatalogException(errors.join(' '));
    final normalizedSku = normalizeSku(input.sku);
    if (!await db.isSkuAvailable(storeId, normalizedSku)) {
      throw CatalogException(
        'SKU ${input.sku.trim()} is already used by another product or variant.',
      );
    }
    if (input.barcode != null && input.barcode!.trim().isNotEmpty) {
      final err = validateBarcode(input.barcode!);
      if (err != null) throw CatalogException('Barcode: $err');
      final clash =
          await (db.select(db.productBarcodes)..where(
                (b) =>
                    b.normalized.equals(normalizeBarcode(input.barcode!)) &
                    b.isActive.equals(true),
              ))
              .getSingleOrNull();
      if (clash != null) {
        throw CatalogException(
          'Barcode "${input.barcode}" is already registered.',
        );
      }
    }

    final now = DateTime.now().toUtc();
    final variantId = _uuid.v4();
    await db.transaction(() async {
      await db
          .into(db.productVariants)
          .insert(
            ProductVariantsCompanion.insert(
              id: variantId,
              productId: productId,
              name: input.name.trim(),
              sku: input.sku.trim(),
              attributesJson: Value(
                jsonEncode(input.attributes.map((a) => a.toJson()).toList()),
              ),
              purchaseCostPaise: Value(input.purchaseCostPaise),
              sellingPricePaise: input.sellingPricePaise,
              mrpPaise: Value(input.mrpPaise),
              createdAt: now,
            ),
          );
      await db
          .into(db.skuRegistry)
          .insert(
            SkuRegistryCompanion.insert(
              id: _uuid.v4(),
              storeId: storeId,
              sku: normalizedSku,
              ownerType: 'variant',
              ownerId: variantId,
              createdAt: now,
            ),
          );
      if (input.barcode != null && input.barcode!.trim().isNotEmpty) {
        await db
            .into(db.productBarcodes)
            .insert(
              ProductBarcodesCompanion.insert(
                id: _uuid.v4(),
                productId: productId,
                variantId: Value(variantId),
                barcode: input.barcode!.trim(),
                isPrimary: const Value(false),
                normalized: Value(normalizeBarcode(input.barcode!)),
                format: Value(detectBarcodeFormat(input.barcode!).name),
                createdAt: Value(now),
              ),
            );
      }
      // A product with variants is a variable product.
      if (product.productType != 'variable') {
        await (db.update(db.products)..where((p) => p.id.equals(productId)))
            .write(const ProductsCompanion(productType: Value('variable')));
      }
      await db.recordAudit(
        action: 'variant_created',
        entityType: 'variant',
        entityId: variantId,
        detailsJson: jsonEncode({
          'product': productId,
          'name': input.name.trim(),
          'sku': input.sku.trim(),
        }),
      );
    });
    return variantId;
  }

  Future<void> updateVariant(String variantId, VariantInput input) async {
    final storeId = await _storeId();
    final existing = await (db.select(
      db.productVariants,
    )..where((v) => v.id.equals(variantId))).getSingleOrNull();
    if (existing == null) throw const CatalogException('Variant not found.');
    final errors = validateVariant(
      name: input.name,
      sku: input.sku,
      sellingPricePaise: input.sellingPricePaise,
      purchaseCostPaise: input.purchaseCostPaise,
      mrpPaise: input.mrpPaise,
      attributes: input.attributes,
    );
    if (errors.isNotEmpty) throw CatalogException(errors.join(' '));
    final normalizedSku = normalizeSku(input.sku);
    if (normalizeSku(existing.sku) != normalizedSku &&
        !await db.isSkuAvailable(
          storeId,
          normalizedSku,
          excludeOwnerId: variantId,
        )) {
      throw CatalogException(
        'SKU ${input.sku.trim()} is already used by another product or variant.',
      );
    }
    final now = DateTime.now().toUtc();
    await db.transaction(() async {
      if (normalizeSku(existing.sku) != normalizedSku) {
        await (db.update(db.skuRegistry)..where(
              (s) =>
                  s.ownerId.equals(variantId) & s.ownerType.equals('variant'),
            ))
            .write(SkuRegistryCompanion(sku: Value(normalizedSku)));
      }
      await (db.update(
        db.productVariants,
      )..where((v) => v.id.equals(variantId))).write(
        ProductVariantsCompanion(
          name: Value(input.name.trim()),
          sku: Value(input.sku.trim()),
          attributesJson: Value(
            jsonEncode(input.attributes.map((a) => a.toJson()).toList()),
          ),
          purchaseCostPaise: Value(input.purchaseCostPaise),
          sellingPricePaise: Value(input.sellingPricePaise),
          mrpPaise: Value(input.mrpPaise),
          updatedAt: Value(now),
        ),
      );
      await db.recordAudit(
        action: 'variant_updated',
        entityType: 'variant',
        entityId: variantId,
        detailsJson: jsonEncode({'name': input.name.trim()}),
      );
    });
  }

  Future<void> archiveVariant(String variantId) async {
    final existing = await (db.select(
      db.productVariants,
    )..where((v) => v.id.equals(variantId))).getSingleOrNull();
    if (existing == null) throw const CatalogException('Variant not found.');
    await db.transaction(() async {
      await (db.update(
        db.productVariants,
      )..where((v) => v.id.equals(variantId))).write(
        ProductVariantsCompanion(
          isActive: const Value(false),
          updatedAt: Value(DateTime.now().toUtc()),
        ),
      );
      // Deactivate the variant's barcodes so they can be reused; the
      // variant itself is never hard-deleted.
      await (db.update(db.productBarcodes)..where(
            (b) => b.variantId.equals(variantId) & b.isActive.equals(true),
          ))
          .write(const ProductBarcodesCompanion(isActive: Value(false)));
      await db.recordAudit(
        action: 'variant_archived',
        entityType: 'variant',
        entityId: variantId,
      );
    });
  }
}
