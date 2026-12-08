import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/providers.dart';
import '../../app/theme/tokens.dart';
import '../../core/catalog/sku.dart';
import '../../core/catalog/validation.dart';
import '../../core/csv/csv_service.dart';
import '../../core/database/app_database.dart';
import '../../core/money/money.dart';
import '../../shared/widgets/app_widgets.dart';
import '../catalog/catalog_service.dart';
import 'product_detail_page.dart';
import 'product_form_page.dart';
import 'products_providers.dart';

final _dateFormat = DateFormat('dd MMM yyyy');

/// Product catalog: paginated, searchable, filterable product table.
///
/// Pagination is database-backed (25 rows per page) — the table never
/// loads the whole catalog into memory. Mutations go through
/// [CatalogService]; this page only reads through the providers.
class ProductsPage extends ConsumerStatefulWidget {
  const ProductsPage({super.key});

  @override
  ConsumerState<ProductsPage> createState() => _ProductsPageState();
}

class _ProductsPageState extends ConsumerState<ProductsPage> {
  final _searchController = TextEditingController();
  final _selected = <String>{};
  String? _error;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _showError(String message) {
    setState(() => _error = message);
  }

  Future<void> _openForm({String? productId}) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => ProductFormPage(productId: productId)),
    );
    if (saved == true && mounted) {
      refreshCatalog(ref);
      setState(() => _error = null);
    }
  }

  Future<void> _openDetail(String productId) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProductDetailPage(productId: productId),
      ),
    );
    if (mounted) refreshCatalog(ref);
  }

  Future<void> _archive(String productId, String name) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Archive product?'),
        content: Text(
          '"$name" will be archived. Archived products cannot be sold, '
          'but their history is kept. You can restore it later.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Archive'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await ref.read(catalogServiceProvider).archiveProduct(productId);
      refreshCatalog(ref);
    } on CatalogException catch (e) {
      _showError(e.message);
    }
  }

  Future<void> _restore(String productId) async {
    try {
      await ref.read(catalogServiceProvider).restoreProduct(productId);
      refreshCatalog(ref);
    } on CatalogException catch (e) {
      _showError(e.message);
    }
  }

  Future<void> _bulkArchive() async {
    final count = _selected.length;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Archive $count product${count == 1 ? '' : 's'}?'),
        content: const Text(
          'Archived products cannot be sold, but their history is kept. '
          'You can restore them later.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Archive'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await ref
          .read(catalogServiceProvider)
          .archiveProducts(_selected.toList());
      setState(_selected.clear);
      refreshCatalog(ref);
    } on CatalogException catch (e) {
      _showError(e.message);
    }
  }

  Future<void> _exportCsv() async {
    final query = ref.read(productsQueryProvider);
    final db = ref.read(databaseProvider);
    final isActive = switch (query.status) {
      ProductStatusFilter.all => null,
      ProductStatusFilter.active => true,
      ProductStatusFilter.archived => false,
    };
    try {
      // Export the whole filtered set (not just the visible page), capped
      // at 10,000 rows so a huge catalog cannot exhaust memory.
      final result = await db.queryProducts(
        query: query.search,
        categoryId: query.categoryId,
        brandId: query.brandId,
        isActive: isActive,
        sort: query.sort,
        limit: 10000,
      );
      final categories = await db.getAllCategories();
      final brands = await db.getAllBrands();
      final taxes = await db.getAllTaxProfiles();
      final catName = {for (final c in categories) c.id: c.name};
      final brandName = {for (final b in brands) b.id: b.name};
      final taxName = {
        for (final t in taxes) t.id: '${t.name} (${t.rateBps ~/ 100}%)',
      };
      final rows = <Map<String, String>>[];
      for (final product in result.items) {
        final barcodes = await db.barcodesFor(product.id);
        final primary = barcodes.where((b) => b.isPrimary).firstOrNull;
        rows.add({
          'name': product.name,
          'sku': product.sku,
          'barcode': primary?.barcode ?? '',
          'category': catName[product.categoryId] ?? '',
          'brand': brandName[product.brandId] ?? product.brand ?? '',
          'description': product.description ?? '',
          'unit': product.unit,
          'purchase_cost': formatPaiseForInput(product.purchaseCostPaise),
          'selling_price': formatPaiseForInput(product.sellingPricePaise),
          'mrp': formatPaiseForInput(product.mrpPaise),
          'hsn': product.hsn ?? '',
          'gst_profile': taxName[product.taxProfileId] ?? '',
          'active': product.isActive ? 'yes' : 'no',
        });
      }
      final csv = CsvService().exportProducts(rows);
      final path = await FilePicker.platform.saveFile(
        dialogTitle: 'Export products as CSV',
        fileName: 'products-export.csv',
        type: FileType.custom,
        allowedExtensions: ['csv'],
      );
      if (path == null) return; // User cancelled the dialog.
      await File(path).writeAsString(csv);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Exported ${rows.length} products to CSV.')),
      );
    } on CatalogException catch (e) {
      _showError(e.message);
    } catch (e) {
      _showError('Export failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = ref.watch(productsQueryProvider);
    final page = ref.watch(productsPageProvider);
    final counts = ref.watch(productsCountsProvider);
    final categories = ref.watch(productCategoriesProvider);
    final brands = ref.watch(productBrandsProvider);
    final taxes = ref.watch(productTaxProfilesProvider);
    final catName = {
      for (final c in categories.valueOrNull ?? <Category>[]) c.id: c.name,
    };
    final brandName = {
      for (final b in brands.valueOrNull ?? <Brand>[]) b.id: b.name,
    };
    final taxLabel = {
      for (final t in taxes.valueOrNull ?? <TaxProfile>[])
        t.id: '${t.name} (${t.rateBps ~/ 100}%)',
    };

    return Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.pagePaddingDesktop),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(child: Text('Products', style: AppText.h1)),
                AppButton(
                  label: 'Export CSV',
                  icon: Icons.download,
                  kind: AppButtonKind.secondary,
                  onPressed: _exportCsv,
                ),
                const SizedBox(width: AppSpacing.sm),
                AppButton(
                  label: 'Add Product',
                  icon: Icons.add,
                  onPressed: () => _openForm(),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            counts.when(
              data: (c) => Text(
                '${c.total} products · ${c.active} active · '
                '${c.archived} archived',
                style: AppText.bodySmall,
              ),
              loading: () => const Text('Loading…', style: AppText.bodySmall),
              error: (_, _) => const Text(
                'Could not load counts.',
                style: AppText.bodySmall,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            counts.when(
              data: (c) => Wrap(
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.md,
                children: [
                  _StatChip(
                    label: 'Total products',
                    value: '${c.total}',
                    icon: Icons.inventory_2_outlined,
                    color: AppColors.accent,
                  ),
                  _StatChip(
                    label: 'Active',
                    value: '${c.active}',
                    icon: Icons.check_circle_outline,
                    color: AppColors.success,
                  ),
                  _StatChip(
                    label: 'Archived',
                    value: '${c.archived}',
                    icon: Icons.archive_outlined,
                    color: AppColors.warning,
                  ),
                  _StatChip(
                    label: 'Multi-barcode',
                    value: '${c.multiBarcode}',
                    icon: Icons.qr_code_outlined,
                    color: AppColors.accentTeal,
                  ),
                ],
              ),
              loading: () => const SizedBox.shrink(),
              error: (_, _) => const SizedBox.shrink(),
            ),
            const SizedBox(height: AppSpacing.lg),
            if (_error != null)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: AppSpacing.lg),
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: AppColors.danger.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(AppRadii.md),
                  border: Border.all(
                    color: AppColors.danger.withValues(alpha: 0.4),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline, color: AppColors.danger),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(child: Text(_error!, style: AppText.bodySmall)),
                    IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => setState(() => _error = null),
                      tooltip: 'Dismiss',
                    ),
                  ],
                ),
              ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: SearchField(
                            controller: _searchController,
                            hint: 'Search name, SKU, barcode, brand, HSN…',
                            onChanged: (v) => ref
                                .read(productsQueryProvider.notifier)
                                .setSearch(v),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: _FilterDropdown<String?>(
                            label: 'Category',
                            value: query.categoryId,
                            items: [
                              const DropdownMenuItem<String?>(
                                value: null,
                                child: Text('All categories'),
                              ),
                              for (final c
                                  in categories.valueOrNull ?? <Category>[])
                                DropdownMenuItem<String?>(
                                  value: c.id,
                                  child: Text(c.name),
                                ),
                            ],
                            onChanged: (v) => ref
                                .read(productsQueryProvider.notifier)
                                .setCategory(v),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: _FilterDropdown<String?>(
                            label: 'Brand',
                            value: query.brandId,
                            items: [
                              const DropdownMenuItem<String?>(
                                value: null,
                                child: Text('All brands'),
                              ),
                              for (final b in brands.valueOrNull ?? <Brand>[])
                                DropdownMenuItem<String?>(
                                  value: b.id,
                                  child: Text(b.name),
                                ),
                            ],
                            onChanged: (v) => ref
                                .read(productsQueryProvider.notifier)
                                .setBrand(v),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: _FilterDropdown<ProductStatusFilter>(
                            label: 'Status',
                            value: query.status,
                            items: const [
                              DropdownMenuItem(
                                value: ProductStatusFilter.all,
                                child: Text('All statuses'),
                              ),
                              DropdownMenuItem(
                                value: ProductStatusFilter.active,
                                child: Text('Active'),
                              ),
                              DropdownMenuItem(
                                value: ProductStatusFilter.archived,
                                child: Text('Archived'),
                              ),
                            ],
                            onChanged: (v) {
                              if (v != null) {
                                ref
                                    .read(productsQueryProvider.notifier)
                                    .setStatus(v);
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: _FilterDropdown<ProductSort>(
                            label: 'Sort by',
                            value: query.sort,
                            items: const [
                              DropdownMenuItem(
                                value: ProductSort.nameAsc,
                                child: Text('Name A–Z'),
                              ),
                              DropdownMenuItem(
                                value: ProductSort.nameDesc,
                                child: Text('Name Z–A'),
                              ),
                              DropdownMenuItem(
                                value: ProductSort.priceAsc,
                                child: Text('Price low–high'),
                              ),
                              DropdownMenuItem(
                                value: ProductSort.priceDesc,
                                child: Text('Price high–low'),
                              ),
                              DropdownMenuItem(
                                value: ProductSort.updatedDesc,
                                child: Text('Recently updated'),
                              ),
                              DropdownMenuItem(
                                value: ProductSort.skuAsc,
                                child: Text('SKU A–Z'),
                              ),
                            ],
                            onChanged: (v) {
                              if (v != null) {
                                ref
                                    .read(productsQueryProvider.notifier)
                                    .setSort(v);
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    if (_selected.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.md),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                          vertical: AppSpacing.sm,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.accent.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(AppRadii.md),
                        ),
                        child: Row(
                          children: [
                            Text(
                              '${_selected.length} selected',
                              style: AppText.bodySmall.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const Spacer(),
                            TextButton.icon(
                              onPressed: _bulkArchive,
                              icon: const Icon(
                                Icons.archive_outlined,
                                size: 18,
                              ),
                              label: const Text('Archive selected'),
                            ),
                            TextButton(
                              onPressed: () => setState(_selected.clear),
                              child: const Text('Clear'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            page.when(
              data: (result) => _ProductTable(
                items: result.items,
                total: result.total,
                page: query.page,
                catName: catName,
                brandName: brandName,
                taxLabel: taxLabel,
                selected: _selected,
                onToggleSelect: (id, selected) {
                  setState(() {
                    if (selected) {
                      _selected.add(id);
                    } else {
                      _selected.remove(id);
                    }
                  });
                },
                onToggleSelectAll: (selected) {
                  setState(() {
                    if (selected) {
                      _selected.addAll(result.items.map((p) => p.id));
                    } else {
                      _selected.removeAll(result.items.map((p) => p.id));
                    }
                  });
                },
                onView: _openDetail,
                onEdit: (id) => _openForm(productId: id),
                onArchive: (p) => _archive(p.id, p.name),
                onRestore: (p) => _restore(p.id),
                onPageChanged: (p) =>
                    ref.read(productsQueryProvider.notifier).setPage(p),
              ),
              loading: () => const LoadingState(message: 'Loading products…'),
              error: (error, _) => ErrorState(
                message: 'Could not load products: $error',
                onRetry: () => ref.invalidate(productsPageProvider),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  const _StatChip({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.md,
      ),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: AppSpacing.sm),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                value,
                style: AppText.h2.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(label, style: AppText.caption),
            ],
          ),
        ],
      ),
    );
  }
}

class _FilterDropdown<T> extends StatelessWidget {
  final String label;
  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;

  const _FilterDropdown({
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          items: items,
          onChanged: onChanged,
          isExpanded: true,
          isDense: true,
        ),
      ),
    );
  }
}

class _ProductTable extends StatelessWidget {
  final List<Product> items;
  final int total;
  final int page;
  final Map<String, String> catName;
  final Map<String, String> brandName;
  final Map<String, String> taxLabel;
  final Set<String> selected;
  final void Function(String id, bool selected) onToggleSelect;
  final void Function(bool selected) onToggleSelectAll;
  final void Function(String id) onView;
  final void Function(String id) onEdit;
  final void Function(Product product) onArchive;
  final void Function(Product product) onRestore;
  final void Function(int page) onPageChanged;

  const _ProductTable({
    required this.items,
    required this.total,
    required this.page,
    required this.catName,
    required this.brandName,
    required this.taxLabel,
    required this.selected,
    required this.onToggleSelect,
    required this.onToggleSelectAll,
    required this.onView,
    required this.onEdit,
    required this.onArchive,
    required this.onRestore,
    required this.onPageChanged,
  });

  @override
  Widget build(BuildContext context) {
    final totalPages = total == 0 ? 1 : (total / productsPageSize).ceil();
    final allSelected =
        items.isNotEmpty && items.every((p) => selected.contains(p.id));
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (items.isEmpty)
            const EmptyState(
              icon: Icons.inventory_2_outlined,
              title: 'No products found',
              message: 'Try a different search or filter, or add a product.',
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                showCheckboxColumn: false,
                columns: const [
                  DataColumn(label: Text('')),
                  DataColumn(label: Text('')),
                  DataColumn(label: Text('Product')),
                  DataColumn(label: Text('SKU')),
                  DataColumn(label: Text('Primary barcode')),
                  DataColumn(label: Text('Category')),
                  DataColumn(label: Text('Brand')),
                  DataColumn(label: Text('Cost'), numeric: true),
                  DataColumn(label: Text('Price'), numeric: true),
                  DataColumn(label: Text('MRP'), numeric: true),
                  DataColumn(label: Text('Tax')),
                  DataColumn(label: Text('Status')),
                  DataColumn(label: Text('Updated')),
                  DataColumn(label: Text('Actions')),
                ],
                rows: [
                  for (final product in items)
                    DataRow(
                      cells: [
                        DataCell(
                          Checkbox(
                            value: selected.contains(product.id),
                            onChanged: (v) =>
                                onToggleSelect(product.id, v ?? false),
                          ),
                        ),
                        DataCell(_Thumbnail(product: product)),
                        DataCell(
                          SizedBox(
                            width: 180,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  product.name,
                                  style: AppText.body.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  unitLabel(product.unit),
                                  style: AppText.caption,
                                ),
                              ],
                            ),
                          ),
                        ),
                        DataCell(Text(product.sku)),
                        DataCell(_PrimaryBarcodeCell(productId: product.id)),
                        DataCell(Text(catName[product.categoryId] ?? '—')),
                        DataCell(
                          Text(
                            brandName[product.brandId] ?? product.brand ?? '—',
                          ),
                        ),
                        DataCell(
                          Text(Money(product.purchaseCostPaise).format()),
                        ),
                        DataCell(
                          Text(Money(product.sellingPricePaise).format()),
                        ),
                        DataCell(Text(Money(product.mrpPaise).format())),
                        DataCell(Text(taxLabel[product.taxProfileId] ?? '—')),
                        DataCell(
                          product.isActive
                              ? const StatusChip(
                                  label: 'Active',
                                  color: AppColors.success,
                                )
                              : const StatusChip(
                                  label: 'Archived',
                                  color: AppColors.warning,
                                ),
                        ),
                        DataCell(Text(_dateFormat.format(product.updatedAt))),
                        DataCell(
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.visibility_outlined),
                                tooltip: 'View details',
                                onPressed: () => onView(product.id),
                              ),
                              IconButton(
                                icon: const Icon(Icons.edit_outlined),
                                tooltip: product.isActive
                                    ? 'Edit'
                                    : 'Archived — restore to edit',
                                onPressed: product.isActive
                                    ? () => onEdit(product.id)
                                    : null,
                              ),
                              if (product.isActive)
                                IconButton(
                                  icon: const Icon(Icons.archive_outlined),
                                  tooltip: 'Archive',
                                  onPressed: () => onArchive(product),
                                )
                              else
                                IconButton(
                                  icon: const Icon(Icons.unarchive_outlined),
                                  tooltip: 'Restore',
                                  onPressed: () => onRestore(product),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.sm,
            ),
            child: Row(
              children: [
                Checkbox(
                  value: allSelected,
                  tristate: true,
                  onChanged: (v) => onToggleSelectAll(v ?? false),
                ),
                Text(
                  '$total product${total == 1 ? '' : 's'} · '
                  'Page ${page + 1} of $totalPages',
                  style: AppText.bodySmall,
                ),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.chevron_left),
                  tooltip: 'Previous page',
                  onPressed: page > 0 ? () => onPageChanged(page - 1) : null,
                ),
                IconButton(
                  icon: const Icon(Icons.chevron_right),
                  tooltip: 'Next page',
                  onPressed: page + 1 < totalPages
                      ? () => onPageChanged(page + 1)
                      : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Thumbnail cell: a tinted tile; products with a stored image show a
/// filled photo icon instead of the outline.
class _Thumbnail extends StatelessWidget {
  final Product product;
  const _Thumbnail({required this.product});

  @override
  Widget build(BuildContext context) {
    final hasImage = product.imagePath != null;
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: (hasImage ? AppColors.accentTeal : AppColors.accent).withValues(
          alpha: 0.12,
        ),
        borderRadius: BorderRadius.circular(AppRadii.sm),
      ),
      child: Icon(
        hasImage ? Icons.image : Icons.inventory_2_outlined,
        size: 20,
        color: hasImage ? AppColors.accentTeal : AppColors.accent,
      ),
    );
  }
}

/// Primary barcode for one row, loaded lazily per product. The table
/// itself stays paginated; this is one tiny lookup per visible row.
class _PrimaryBarcodeCell extends ConsumerWidget {
  final String productId;
  const _PrimaryBarcodeCell({required this.productId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final barcodes = ref.watch(productBarcodesProvider(productId));
    return barcodes.when(
      data: (list) {
        final primary = list.where((b) => b.isPrimary).firstOrNull;
        final shown = primary ?? list.firstOrNull;
        return Text(shown?.barcode ?? '—');
      },
      loading: () => const Text('…'),
      error: (_, _) => const Text('—'),
    );
  }
}
