import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../core/database/app_database.dart';
import '../../core/storage/data_directory.dart';
import 'catalog_service.dart';

/// Local product image storage.
///
/// - Files live under the resolved data directory
///   (`<data>/product_images/<productId>/<uuid>.<ext>` — see
///   [DataDirectory]); the database stores only the relative path —
///   never an absolute external path.
/// - Accepted formats: JPEG, PNG, WebP. Validation checks the file header
///   (magic bytes), not just the extension, and enforces a 5 MB limit.
/// - Files are never executed and never uploaded anywhere.
/// - The first image for a product becomes its primary image; the product
///   row caches the primary image's relative path for fast list rendering.
class ProductImageService {
  final AppDatabase db;
  ProductImageService(this.db);

  static const int maxBytes = 5 * 1024 * 1024;
  static const _allowedExtensions = {'jpg', 'jpeg', 'png', 'webp'};

  Future<Directory> get imagesDir async {
    final resolved = await DataDirectory.resolve();
    final dir = DataDirectory.imagesDirectory(resolved.base);
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// Validates a candidate image file. Returns null when acceptable,
  /// otherwise a human-readable error.
  Future<String?> validateImage(File file) async {
    if (!await file.exists()) return 'Image file does not exist.';
    final length = await file.length();
    if (length == 0) return 'Image file is empty.';
    if (length > maxBytes) {
      return 'Image is larger than 5 MB.';
    }
    final ext = p.extension(file.path).toLowerCase().replaceFirst('.', '');
    if (!_allowedExtensions.contains(ext)) {
      return 'Only JPG, PNG and WebP images are supported.';
    }
    final header = await file.openRead(0, 12).first;
    if (!_matchesMagicBytes(header, ext)) {
      return 'The file does not look like a $ext image.';
    }
    return null;
  }

  bool _matchesMagicBytes(List<int> header, String ext) {
    bool startsWith(List<int> magic) {
      if (header.length < magic.length) return false;
      for (var i = 0; i < magic.length; i++) {
        if (header[i] != magic[i]) return false;
      }
      return true;
    }

    return switch (ext) {
      'jpg' || 'jpeg' => startsWith([0xFF, 0xD8, 0xFF]),
      'png' => startsWith([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
      'webp' =>
        startsWith([0x52, 0x49, 0x46, 0x46]) && // RIFF
            header.length >= 12 &&
            header[8] == 0x57 && // W
            header[9] == 0x45 && // E
            header[10] == 0x42 && // B
            header[11] == 0x50, // P
      _ => false,
    };
  }

  /// Copies [file] into the app-data image directory and records it.
  /// Returns the created image row.
  Future<ProductImage> addImage(String productId, File file) async {
    final error = await validateImage(file);
    if (error != null) throw CatalogException(error);
    final product = await (db.select(
      db.products,
    )..where((p) => p.id.equals(productId))).getSingleOrNull();
    if (product == null) throw const CatalogException('Product not found.');
    final ext = p.extension(file.path).toLowerCase().replaceFirst('.', '');
    final fileName = '${const Uuid().v4()}.$ext';
    final relativePath = p.join('product_images', productId, fileName);
    final dir = await imagesDir;
    final targetDir = Directory(p.join(dir.path, productId));
    if (!await targetDir.exists()) await targetDir.create(recursive: true);
    final target = File(p.join(targetDir.path, fileName));
    await file.copy(target.path);

    final existing = await db.imagesForProduct(productId);
    final isPrimary = existing.isEmpty;
    final now = DateTime.now().toUtc();
    final imageId = const Uuid().v4();
    await db.transaction(() async {
      await db
          .into(db.productImages)
          .insert(
            ProductImagesCompanion.insert(
              id: imageId,
              productId: productId,
              fileName: fileName,
              relativePath: relativePath,
              isPrimary: Value(isPrimary),
              createdAt: now,
            ),
          );
      if (isPrimary) {
        await (db.update(db.products)..where((pr) => pr.id.equals(productId)))
            .write(ProductsCompanion(imagePath: Value(relativePath)));
      }
      await db.recordAudit(
        action: 'product_image_added',
        entityType: 'product',
        entityId: productId,
        detailsJson: '{"image": "$fileName"}',
      );
    });
    return await (db.select(
      db.productImages,
    )..where((i) => i.id.equals(imageId))).getSingle();
  }

  Future<void> removeImage(String imageId) async {
    final image = await (db.select(
      db.productImages,
    )..where((i) => i.id.equals(imageId))).getSingleOrNull();
    if (image == null) throw const CatalogException('Image not found.');
    final wasPrimary = image.isPrimary;
    await db.transaction(() async {
      await (db.delete(
        db.productImages,
      )..where((i) => i.id.equals(imageId))).go();
      if (wasPrimary) {
        final remaining = await db.imagesForProduct(image.productId);
        String? nextPrimary;
        if (remaining.isNotEmpty) {
          final next = remaining.first;
          await (db.update(db.productImages)
                ..where((i) => i.id.equals(next.id)))
              .write(const ProductImagesCompanion(isPrimary: Value(true)));
          nextPrimary = next.relativePath;
        }
        await (db.update(db.products)
              ..where((pr) => pr.id.equals(image.productId)))
            .write(ProductsCompanion(imagePath: Value(nextPrimary)));
      }
      await db.recordAudit(
        action: 'product_image_removed',
        entityType: 'product',
        entityId: image.productId,
        detailsJson: '{"image": "${image.fileName}"}',
      );
    });
    // Delete the file after the DB transaction commits.
    final dir = await imagesDir;
    final file = File(p.join(dir.path, image.productId, image.fileName));
    if (await file.exists()) await file.delete();
  }

  Future<void> setPrimary(String imageId) async {
    final image = await (db.select(
      db.productImages,
    )..where((i) => i.id.equals(imageId))).getSingleOrNull();
    if (image == null) throw const CatalogException('Image not found.');
    await db.transaction(() async {
      await (db.update(db.productImages)..where(
            (i) =>
                i.productId.equals(image.productId) & i.isPrimary.equals(true),
          ))
          .write(const ProductImagesCompanion(isPrimary: Value(false)));
      await (db.update(db.productImages)..where((i) => i.id.equals(imageId)))
          .write(const ProductImagesCompanion(isPrimary: Value(true)));
      await (db.update(db.products)
            ..where((pr) => pr.id.equals(image.productId)))
          .write(ProductsCompanion(imagePath: Value(image.relativePath)));
    });
  }

  /// Resolves a stored image row to a File in the app-data directory,
  /// or null when the file is missing from disk.
  Future<File?> fileFor(ProductImage image) async {
    final dir = await imagesDir;
    final file = File(p.join(dir.path, image.productId, image.fileName));
    return await file.exists() ? file : null;
  }
}
