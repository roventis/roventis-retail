import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/database/app_database.dart';
import '../catalog/barcode_service.dart';
import '../catalog/catalog_service.dart';
import '../catalog/image_service.dart';
import '../catalog/taxonomy_service.dart';

/// Riverpod providers for the Phase 2 product catalog UI.
///
/// Widgets never call the database directly: they watch these providers
/// (queries) and call the catalog services (mutations) through the service
/// providers below. Money stays integer paise throughout.

// -- Services ---------------------------------------------------------------

final catalogServiceProvider = Provider<CatalogService>((ref) {
  return CatalogService(ref.watch(databaseProvider));
});

final taxonomyServiceProvider = Provider<TaxonomyService>((ref) {
  return TaxonomyService(ref.watch(databaseProvider));
});

final barcodeServiceProvider = Provider<BarcodeService>((ref) {
  return BarcodeService(ref.watch(databaseProvider));
});

final productImageServiceProvider = Provider<ProductImageService>((ref) {
  return ProductImageService(ref.watch(databaseProvider));
});

/// The current store id, needed for SKU generation. Null when no store
/// has been set up yet.
final storeIdProvider = FutureProvider<String?>((ref) async {
  final db = ref.watch(databaseProvider);
  final store = await db.getStore();
  return store?.id;
});

// -- Catalog query state ----------------------------------------------------

enum ProductStatusFilter { all, active, archived }

/// Immutable catalog query: search text (debounced), filters, sort, page.
class ProductsQuery {
  final String search;
  final String? categoryId;
  final String? brandId;
  final ProductStatusFilter status;
  final ProductSort sort;
  final int page;

  const ProductsQuery({
    this.search = '',
    this.categoryId,
    this.brandId,
    this.status = ProductStatusFilter.all,
    this.sort = ProductSort.nameAsc,
    this.page = 0,
  });

  ProductsQuery copyWith({
    String? search,
    String? categoryId,
    String? brandId,
    ProductStatusFilter? status,
    ProductSort? sort,
    int? page,
    bool clearCategory = false,
    bool clearBrand = false,
  }) {
    return ProductsQuery(
      search: search ?? this.search,
      categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
      brandId: clearBrand ? null : (brandId ?? this.brandId),
      status: status ?? this.status,
      sort: sort ?? this.sort,
      page: page ?? this.page,
    );
  }
}

/// StateNotifier for the catalog query. Search text is debounced 300 ms so
/// typing does not fire a database query per keystroke; every other change
/// applies immediately and resets to page 0.
class ProductsQueryNotifier extends StateNotifier<ProductsQuery> {
  ProductsQueryNotifier() : super(const ProductsQuery());

  Timer? _debounce;

  void setSearch(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (state.search != value) {
        state = state.copyWith(search: value, page: 0);
      }
    });
  }

  void setCategory(String? categoryId) {
    state = categoryId == null
        ? state.copyWith(clearCategory: true, page: 0)
        : state.copyWith(categoryId: categoryId, page: 0);
  }

  void setBrand(String? brandId) {
    state = brandId == null
        ? state.copyWith(clearBrand: true, page: 0)
        : state.copyWith(brandId: brandId, page: 0);
  }

  void setStatus(ProductStatusFilter status) {
    state = state.copyWith(status: status, page: 0);
  }

  void setSort(ProductSort sort) {
    state = state.copyWith(sort: sort, page: 0);
  }

  void setPage(int page) {
    state = state.copyWith(page: page);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }
}

final productsQueryProvider =
    StateNotifierProvider<ProductsQueryNotifier, ProductsQuery>(
      (ref) => ProductsQueryNotifier(),
    );

/// Page size for the catalog table. The table never loads all rows.
const int productsPageSize = 25;

// -- Catalog queries ----------------------------------------------------------

/// The current page of products for the active query (items + total).
final productsPageProvider = FutureProvider<({List<Product> items, int total})>(
  (ref) async {
    final db = ref.watch(databaseProvider);
    final query = ref.watch(productsQueryProvider);
    final isActive = switch (query.status) {
      ProductStatusFilter.all => null,
      ProductStatusFilter.active => true,
      ProductStatusFilter.archived => false,
    };
    return db.queryProducts(
      query: query.search,
      categoryId: query.categoryId,
      brandId: query.brandId,
      isActive: isActive,
      sort: query.sort,
      limit: productsPageSize,
      offset: query.page * productsPageSize,
    );
  },
);

class ProductCounts {
  final int total;
  final int active;
  final int archived;
  final int multiBarcode;

  const ProductCounts({
    required this.total,
    required this.active,
    required this.archived,
    required this.multiBarcode,
  });
}

final productsCountsProvider = FutureProvider<ProductCounts>((ref) async {
  final db = ref.watch(databaseProvider);
  final total = await db.countProducts();
  final active = await db.countProducts(isActive: true);
  final multi = await db.countProductsWithMultipleBarcodes();
  return ProductCounts(
    total: total,
    active: active,
    archived: total - active,
    multiBarcode: multi,
  );
});

/// Lookup lists for the catalog filters and the product form.
final productCategoriesProvider = FutureProvider<List<Category>>((ref) async {
  final db = ref.watch(databaseProvider);
  return db.getAllCategories();
});

final productBrandsProvider = FutureProvider<List<Brand>>((ref) async {
  final db = ref.watch(databaseProvider);
  return db.getAllBrands();
});

final productTaxProfilesProvider = FutureProvider<List<TaxProfile>>((
  ref,
) async {
  final db = ref.watch(databaseProvider);
  return db.getAllTaxProfiles();
});

final productHsnProvider = FutureProvider<List<HsnClassification>>((ref) async {
  final db = ref.watch(databaseProvider);
  return db.getAllHsn();
});

// -- Single-product queries ---------------------------------------------------

final productDetailProvider = FutureProvider.family<Product?, String>((
  ref,
  productId,
) async {
  final db = ref.watch(databaseProvider);
  final rows = await (db.select(
    db.products,
  )..where((p) => p.id.equals(productId))).get();
  return rows.isEmpty ? null : rows.first;
});

final productBarcodesProvider =
    FutureProvider.family<List<ProductBarcode>, String>((ref, productId) async {
      final db = ref.watch(databaseProvider);
      return db.barcodesFor(productId);
    });

final productVariantsProvider =
    FutureProvider.family<List<ProductVariant>, String>((ref, productId) async {
      final db = ref.watch(databaseProvider);
      return db.variantsForProduct(productId);
    });

final productImagesProvider = FutureProvider.family<List<ProductImage>, String>(
  (ref, productId) async {
    final db = ref.watch(databaseProvider);
    return db.imagesForProduct(productId);
  },
);

final productAuditProvider = FutureProvider.family<List<AuditLogData>, String>((
  ref,
  productId,
) async {
  final db = ref.watch(databaseProvider);
  return db.auditForEntity('product', productId);
});

// -- Invalidation helpers -----------------------------------------------------

/// Refresh the catalog list and counts after a mutation.
void refreshCatalog(WidgetRef ref) {
  ref.invalidate(productsPageProvider);
  ref.invalidate(productsCountsProvider);
}

/// Refresh everything that shows one product (detail page + form sections).
void refreshProductDetail(WidgetRef ref, String productId) {
  ref.invalidate(productDetailProvider(productId));
  ref.invalidate(productBarcodesProvider(productId));
  ref.invalidate(productVariantsProvider(productId));
  ref.invalidate(productImagesProvider(productId));
  ref.invalidate(productAuditProvider(productId));
  refreshCatalog(ref);
}
