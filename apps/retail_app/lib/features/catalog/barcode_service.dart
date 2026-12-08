import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/barcode/barcode.dart';
import '../../core/database/app_database.dart';
import 'catalog_service.dart';

const _uuid = Uuid();

/// Result of a barcode lookup: the product, and the variant when the
/// barcode belongs to one.
class BarcodeLookup {
  final Product product;
  final ProductVariant? variant;
  final ProductBarcode barcode;

  const BarcodeLookup({
    required this.product,
    required this.barcode,
    this.variant,
  });
}

/// Barcode registry operations. Uniqueness is enforced by the database
/// (partial unique index on normalized value for active barcodes); the
/// service adds validation and audit on top. Archived products never
/// release their barcodes — only an explicit deactivation does.
class BarcodeService {
  final AppDatabase db;
  BarcodeService(this.db);

  Future<BarcodeLookup?> lookup(String raw) async {
    final normalized = normalizeBarcode(raw);
    if (normalized.isEmpty) return null;
    final row =
        await (db.select(db.productBarcodes)..where(
              (b) => b.normalized.equals(normalized) & b.isActive.equals(true),
            ))
            .getSingleOrNull();
    if (row == null) return null;
    final product = await (db.select(
      db.products,
    )..where((p) => p.id.equals(row.productId))).getSingleOrNull();
    if (product == null) return null;
    ProductVariant? variant;
    if (row.variantId != null) {
      variant = await (db.select(
        db.productVariants,
      )..where((v) => v.id.equals(row.variantId!))).getSingleOrNull();
    }
    return BarcodeLookup(product: product, variant: variant, barcode: row);
  }

  Future<String> addBarcode({
    required String productId,
    String? variantId,
    required String value,
    bool isPrimary = false,
  }) async {
    final error = validateBarcode(value);
    if (error != null) throw CatalogException(error);
    final product = await (db.select(
      db.products,
    )..where((p) => p.id.equals(productId))).getSingleOrNull();
    if (product == null) throw const CatalogException('Product not found.');
    if (variantId != null) {
      final variant = await (db.select(
        db.productVariants,
      )..where((v) => v.id.equals(variantId))).getSingleOrNull();
      if (variant == null || variant.productId != productId) {
        throw const CatalogException('Variant not found for this product.');
      }
    }
    final normalized = normalizeBarcode(value);
    final clash =
        await (db.select(db.productBarcodes)..where(
              (b) => b.normalized.equals(normalized) & b.isActive.equals(true),
            ))
            .getSingleOrNull();
    if (clash != null) {
      throw CatalogException(
        'Barcode "$value" is already registered to another product.',
      );
    }
    final id = _uuid.v4();
    final now = DateTime.now().toUtc();
    await db.transaction(() async {
      if (isPrimary) {
        await (db.update(db.productBarcodes)..where(
              (b) => b.productId.equals(productId) & b.isPrimary.equals(true),
            ))
            .write(const ProductBarcodesCompanion(isPrimary: Value(false)));
      }
      await db
          .into(db.productBarcodes)
          .insert(
            ProductBarcodesCompanion.insert(
              id: id,
              productId: productId,
              variantId: Value(variantId),
              barcode: value.trim(),
              isPrimary: Value(isPrimary),
              normalized: Value(normalized),
              format: Value(detectBarcodeFormat(value).name),
              createdAt: Value(now),
            ),
          );
      await db.recordAudit(
        action: 'barcode_added',
        entityType: 'barcode',
        entityId: id,
        detailsJson: jsonEncode({
          'product': productId,
          'barcode': value.trim(),
          'format': detectBarcodeFormat(value).name,
        }),
      );
    });
    return id;
  }

  Future<void> setPrimary(String barcodeId) async {
    final row = await (db.select(
      db.productBarcodes,
    )..where((b) => b.id.equals(barcodeId))).getSingleOrNull();
    if (row == null) throw const CatalogException('Barcode not found.');
    if (!row.isActive) {
      throw const CatalogException(
        'Cannot make a deactivated barcode primary.',
      );
    }
    await db.transaction(() async {
      await (db.update(db.productBarcodes)..where(
            (b) => b.productId.equals(row.productId) & b.isPrimary.equals(true),
          ))
          .write(const ProductBarcodesCompanion(isPrimary: Value(false)));
      await (db.update(db.productBarcodes)
            ..where((b) => b.id.equals(barcodeId)))
          .write(const ProductBarcodesCompanion(isPrimary: Value(true)));
      await db.recordAudit(
        action: 'barcode_set_primary',
        entityType: 'barcode',
        entityId: barcodeId,
        detailsJson: jsonEncode({'product': row.productId}),
      );
    });
  }

  Future<void> deactivateBarcode(String barcodeId) async {
    final row = await (db.select(
      db.productBarcodes,
    )..where((b) => b.id.equals(barcodeId))).getSingleOrNull();
    if (row == null) throw const CatalogException('Barcode not found.');
    await db.transaction(() async {
      await (db.update(
        db.productBarcodes,
      )..where((b) => b.id.equals(barcodeId))).write(
        const ProductBarcodesCompanion(
          isActive: Value(false),
          isPrimary: Value(false),
        ),
      );
      await db.recordAudit(
        action: 'barcode_deactivated',
        entityType: 'barcode',
        entityId: barcodeId,
        detailsJson: jsonEncode({
          'product': row.productId,
          'barcode': row.barcode,
        }),
      );
    });
  }

  /// Moves a barcode to another product/variant. The UI must ask for
  /// explicit confirmation first; the service never reassigns silently.
  /// The old owner keeps an audit trail entry.
  Future<void> reassignBarcode({
    required String barcodeId,
    required String newProductId,
    String? newVariantId,
  }) async {
    final row = await (db.select(
      db.productBarcodes,
    )..where((b) => b.id.equals(barcodeId))).getSingleOrNull();
    if (row == null) throw const CatalogException('Barcode not found.');
    final product = await (db.select(
      db.products,
    )..where((p) => p.id.equals(newProductId))).getSingleOrNull();
    if (product == null) throw const CatalogException('Product not found.');
    if (newVariantId != null) {
      final variant = await (db.select(
        db.productVariants,
      )..where((v) => v.id.equals(newVariantId))).getSingleOrNull();
      if (variant == null || variant.productId != newProductId) {
        throw const CatalogException('Variant not found for this product.');
      }
    }
    await db.transaction(() async {
      await (db.update(
        db.productBarcodes,
      )..where((b) => b.id.equals(barcodeId))).write(
        ProductBarcodesCompanion(
          productId: Value(newProductId),
          variantId: Value(newVariantId),
          isPrimary: const Value(false),
        ),
      );
      await db.recordAudit(
        action: 'barcode_reassigned',
        entityType: 'barcode',
        entityId: barcodeId,
        detailsJson: jsonEncode({
          'from_product': row.productId,
          'to_product': newProductId,
          'barcode': row.barcode,
        }),
      );
    });
  }

  /// History of a barcode = its audit events, newest first.
  Future<List<AuditLogData>> history(String barcodeId) {
    return db.auditForEntity('barcode', barcodeId);
  }
}
