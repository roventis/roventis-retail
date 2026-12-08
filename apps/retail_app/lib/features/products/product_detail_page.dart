import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/tokens.dart';
import '../../core/catalog/sku.dart';
import '../../core/catalog/validation.dart';
import '../../core/database/app_database.dart';
import '../../core/money/money.dart';
import '../../shared/widgets/app_widgets.dart';
import '../catalog/catalog_service.dart';
import 'product_form_page.dart';
import 'products_providers.dart';

final _dateTimeFormat = DateFormat('dd MMM yyyy, HH:mm');

/// Read-only product details: image, identity, pricing, tax, barcodes,
/// variants, timestamps and audit history, with Edit / Archive / Restore
/// actions. All data comes from the product providers; mutations go
/// through [CatalogService].
class ProductDetailPage extends ConsumerStatefulWidget {
  final String productId;
  const ProductDetailPage({super.key, required this.productId});

  @override
  ConsumerState<ProductDetailPage> createState() => _ProductDetailPageState();
}

class _ProductDetailPageState extends ConsumerState<ProductDetailPage> {
  String? _error;

  Future<void> _openEdit() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ProductFormPage(productId: widget.productId),
      ),
    );
    if (saved == true && mounted) {
      refreshProductDetail(ref, widget.productId);
    }
  }

  Future<void> _archive(Product product) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Archive product?'),
        content: Text(
          '"${product.name}" will be archived. Archived products cannot '
          'be sold, but their history is kept. You can restore it later.',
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
      await ref.read(catalogServiceProvider).archiveProduct(product.id);
      refreshProductDetail(ref, widget.productId);
    } on CatalogException catch (e) {
      setState(() => _error = e.message);
    }
  }

  Future<void> _restore(Product product) async {
    try {
      await ref.read(catalogServiceProvider).restoreProduct(product.id);
      refreshProductDetail(ref, widget.productId);
    } on CatalogException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final productAsync = ref.watch(productDetailProvider(widget.productId));
    final categories = ref.watch(productCategoriesProvider);
    final brands = ref.watch(productBrandsProvider);
    final taxes = ref.watch(productTaxProfilesProvider);
    final hsnList = ref.watch(productHsnProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Product details')),
      body: productAsync.when(
        data: (product) {
          if (product == null) {
            return const ErrorState(message: 'Product not found.');
          }
          final catName = (categories.valueOrNull ?? <Category>[])
              .where((c) => c.id == product.categoryId)
              .map((c) => c.name)
              .firstOrNull;
          final brandName = (brands.valueOrNull ?? <Brand>[])
              .where((b) => b.id == product.brandId)
              .map((b) => b.name)
              .firstOrNull;
          final tax = (taxes.valueOrNull ?? <TaxProfile>[])
              .where((t) => t.id == product.taxProfileId)
              .firstOrNull;
          final hsn = (hsnList.valueOrNull ?? <HsnClassification>[])
              .where((h) => h.id == product.hsnClassificationId)
              .firstOrNull;

          return SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.pagePaddingDesktop),
            child: Center(
              child: SizedBox(
                width: 900,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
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
                            const Icon(
                              Icons.error_outline,
                              color: AppColors.danger,
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: Text(_error!, style: AppText.bodySmall),
                            ),
                            IconButton(
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: () => setState(() => _error = null),
                              tooltip: 'Dismiss',
                            ),
                          ],
                        ),
                      ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _ProductImageView(productId: product.id),
                        const SizedBox(width: AppSpacing.lg),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      product.name,
                                      style: AppText.h1,
                                    ),
                                  ),
                                  product.isActive
                                      ? const StatusChip(
                                          label: 'Active',
                                          color: AppColors.success,
                                        )
                                      : const StatusChip(
                                          label: 'Archived',
                                          color: AppColors.warning,
                                        ),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              if (product.description != null &&
                                  product.description!.isNotEmpty)
                                Text(product.description!, style: AppText.body),
                              const SizedBox(height: AppSpacing.md),
                              Wrap(
                                spacing: AppSpacing.lg,
                                runSpacing: AppSpacing.sm,
                                children: [
                                  _Fact(label: 'SKU', value: product.sku),
                                  _Fact(
                                    label: 'Category',
                                    value: catName ?? '—',
                                  ),
                                  _Fact(
                                    label: 'Brand',
                                    value: brandName ?? product.brand ?? '—',
                                  ),
                                  _Fact(
                                    label: 'Type',
                                    value: product.productType == 'variable'
                                        ? 'Variable'
                                        : 'Simple',
                                  ),
                                  _Fact(
                                    label: 'Unit',
                                    value: unitLabel(product.unit),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xl),
                    Row(
                      children: [
                        AppButton(
                          label: 'Edit',
                          icon: Icons.edit_outlined,
                          onPressed: product.isActive ? _openEdit : null,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        if (product.isActive)
                          AppButton(
                            label: 'Archive',
                            icon: Icons.archive_outlined,
                            kind: AppButtonKind.secondary,
                            onPressed: () => _archive(product),
                          )
                        else
                          AppButton(
                            label: 'Restore',
                            icon: Icons.unarchive_outlined,
                            kind: AppButtonKind.secondary,
                            onPressed: () => _restore(product),
                          ),
                      ],
                    ),
                    if (!product.isActive) ...[
                      const SizedBox(height: AppSpacing.md),
                      const Text(
                        'Archived products cannot be sold. Restore the '
                        'product to edit it or sell it again.',
                        style: AppText.bodySmall,
                      ),
                    ],
                    const SizedBox(height: AppSpacing.xl),
                    _DetailCard(
                      title: 'Pricing',
                      child: Wrap(
                        spacing: AppSpacing.xxxl,
                        runSpacing: AppSpacing.md,
                        children: [
                          _MoneyFact(
                            label: 'Purchase cost',
                            paise: product.purchaseCostPaise,
                          ),
                          _MoneyFact(
                            label: 'Selling price',
                            paise: product.sellingPricePaise,
                          ),
                          _MoneyFact(label: 'MRP', paise: product.mrpPaise),
                          _Fact(
                            label: 'Reorder level',
                            value: '${product.reorderLevel} units',
                          ),
                        ],
                      ),
                    ),
                    _DetailCard(
                      title: 'Tax & HSN',
                      child: Wrap(
                        spacing: AppSpacing.xxxl,
                        runSpacing: AppSpacing.md,
                        children: [
                          _Fact(
                            label: 'Tax profile',
                            value: tax == null
                                ? '—'
                                : '${tax.name} (${tax.rateBps ~/ 100}%)'
                                      '${tax.isInclusive ? ' inclusive' : ' exclusive'}',
                          ),
                          _Fact(label: 'HSN / SAC', value: product.hsn ?? '—'),
                          _Fact(
                            label: 'HSN classification',
                            value: hsn == null
                                ? '—'
                                : '${hsn.code} (${hsn.type})',
                          ),
                        ],
                      ),
                    ),
                    _DetailCard(
                      title: 'Barcodes',
                      child: _BarcodesList(productId: product.id),
                    ),
                    _DetailCard(
                      title: 'Variants',
                      child: _VariantsList(productId: product.id),
                    ),
                    _DetailCard(
                      title: 'Record',
                      child: Wrap(
                        spacing: AppSpacing.xxxl,
                        runSpacing: AppSpacing.md,
                        children: [
                          _Fact(
                            label: 'Created',
                            value: _dateTimeFormat.format(product.createdAt),
                          ),
                          _Fact(
                            label: 'Last updated',
                            value: _dateTimeFormat.format(product.updatedAt),
                          ),
                          _Fact(label: 'Product ID', value: product.id),
                        ],
                      ),
                    ),
                    _DetailCard(
                      title: 'Audit history',
                      child: _AuditList(productId: product.id),
                    ),
                    const SizedBox(height: AppSpacing.xxl),
                  ],
                ),
              ),
            ),
          );
        },
        loading: () => const LoadingState(message: 'Loading product…'),
        error: (error, _) =>
            ErrorState(message: 'Could not load product: $error'),
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  final String label;
  final String value;
  const _Fact({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label.toUpperCase(), style: AppText.caption),
        const SizedBox(height: AppSpacing.xs),
        Text(value, style: AppText.body),
      ],
    );
  }
}

class _MoneyFact extends StatelessWidget {
  final String label;
  final int paise;
  const _MoneyFact({required this.label, required this.paise});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label.toUpperCase(), style: AppText.caption),
        const SizedBox(height: AppSpacing.xs),
        Text(
          Money(paise).format(),
          style: AppText.body.copyWith(
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _DetailCard extends StatelessWidget {
  final String title;
  final Widget child;
  const _DetailCard({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: AppText.h2),
            const SizedBox(height: AppSpacing.md),
            child,
          ],
        ),
      ),
    );
  }
}

/// Primary product image (or a placeholder tile when there is none).
class _ProductImageView extends ConsumerWidget {
  final String productId;
  const _ProductImageView({required this.productId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final images = ref.watch(productImagesProvider(productId));
    return images.when(
      data: (list) {
        final primary = list.where((i) => i.isPrimary).firstOrNull;
        final shown = primary ?? list.firstOrNull;
        if (shown == null) {
          return Container(
            width: 160,
            height: 160,
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(AppRadii.lg),
            ),
            child: const Icon(
              Icons.image_outlined,
              size: 48,
              color: AppColors.textSecondary,
            ),
          );
        }
        return FutureBuilder<File?>(
          future: ref.read(productImageServiceProvider).fileFor(shown),
          builder: (context, snapshot) {
            final file = snapshot.data;
            if (file == null) {
              return Container(
                width: 160,
                height: 160,
                decoration: BoxDecoration(
                  color: AppColors.accent.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(AppRadii.lg),
                ),
                child: const Icon(
                  Icons.broken_image_outlined,
                  size: 48,
                  color: AppColors.textSecondary,
                ),
              );
            }
            return ClipRRect(
              borderRadius: BorderRadius.circular(AppRadii.lg),
              child: Image.file(
                file,
                width: 160,
                height: 160,
                fit: BoxFit.cover,
              ),
            );
          },
        );
      },
      loading: () => const SizedBox(
        width: 160,
        height: 160,
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (_, _) => const SizedBox(width: 160, height: 160),
    );
  }
}

class _BarcodesList extends ConsumerWidget {
  final String productId;
  const _BarcodesList({required this.productId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final barcodes = ref.watch(productBarcodesProvider(productId));
    return barcodes.when(
      data: (list) {
        if (list.isEmpty) {
          return const Text(
            'No barcodes registered for this product.',
            style: AppText.bodySmall,
          );
        }
        return Column(
          children: [
            for (final barcode in list)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(barcode.barcode),
                subtitle: Text(
                  '${barcode.format.toUpperCase()}'
                  '${barcode.variantId != null ? ' · variant barcode' : ''}'
                  '${barcode.isActive ? '' : ' · deactivated'}',
                  style: AppText.caption,
                ),
                trailing: barcode.isPrimary
                    ? const StatusChip(
                        label: 'Primary',
                        color: AppColors.accent,
                      )
                    : null,
              ),
          ],
        );
      },
      loading: () => const LoadingState(message: 'Loading barcodes…'),
      error: (_, _) => const Text('Could not load barcodes.'),
    );
  }
}

class _VariantsList extends ConsumerWidget {
  final String productId;
  const _VariantsList({required this.productId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final variants = ref.watch(productVariantsProvider(productId));
    return variants.when(
      data: (list) {
        if (list.isEmpty) {
          return const Text(
            'No variants — this is a simple product.',
            style: AppText.bodySmall,
          );
        }
        return Column(
          children: [
            for (final variant in list)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(variant.name),
                subtitle: Text(
                  '${variant.sku} · ${_attributesLabel(variant.attributesJson)}',
                  style: AppText.caption,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!variant.isActive)
                      const StatusChip(
                        label: 'Archived',
                        color: AppColors.warning,
                      ),
                    const SizedBox(width: AppSpacing.sm),
                    Text(
                      Money(variant.sellingPricePaise).format(),
                      style: AppText.body.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
      loading: () => const LoadingState(message: 'Loading variants…'),
      error: (_, _) => const Text('Could not load variants.'),
    );
  }

  static String _attributesLabel(String attributesJson) {
    try {
      final decoded = jsonDecode(attributesJson) as List<dynamic>;
      final attrs = decoded
          .map((e) => VariantAttribute.fromJson(e as Map<String, dynamic>))
          .toList();
      if (attrs.isEmpty) return 'no attributes';
      return attrs.map((a) => a.toString()).join(', ');
    } catch (_) {
      return 'no attributes';
    }
  }
}

class _AuditList extends ConsumerWidget {
  final String productId;
  const _AuditList({required this.productId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final audit = ref.watch(productAuditProvider(productId));
    return audit.when(
      data: (events) {
        if (events.isEmpty) {
          return const Text(
            'No audit events recorded for this product.',
            style: AppText.bodySmall,
          );
        }
        return Column(
          children: [
            for (final event in events)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.history,
                  size: 20,
                  color: AppColors.textSecondary,
                ),
                title: Text(_actionLabel(event.action)),
                subtitle: Text(
                  _dateTimeFormat.format(event.createdAt),
                  style: AppText.caption,
                ),
              ),
          ],
        );
      },
      loading: () => const LoadingState(message: 'Loading audit history…'),
      error: (_, _) => const Text('Could not load audit history.'),
    );
  }

  static String _actionLabel(String action) {
    return switch (action) {
      'product_created' => 'Product created',
      'product_updated' => 'Product updated',
      'product_archived' => 'Product archived',
      'product_restored' => 'Product restored',
      'variant_created' => 'Variant created',
      'variant_updated' => 'Variant updated',
      'variant_archived' => 'Variant archived',
      'barcode_added' => 'Barcode added',
      'barcode_set_primary' => 'Primary barcode changed',
      'barcode_deactivated' => 'Barcode deactivated',
      'barcode_reassigned' => 'Barcode reassigned',
      'product_image_added' => 'Product image added',
      'product_image_removed' => 'Product image removed',
      _ => action.replaceAll('_', ' '),
    };
  }
}
