import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/tokens.dart';
import '../../core/barcode/barcode.dart';
import '../../core/catalog/sku.dart';
import '../../core/catalog/validation.dart';
import '../../core/database/app_database.dart';
import '../../core/money/money.dart';
import '../../shared/widgets/app_widgets.dart';
import '../catalog/catalog_service.dart';
import 'products_providers.dart';

/// Create / edit product form.
///
/// Sections: 1 Basic, 2 Classification, 3 Pricing, 4 Tax & HSN,
/// 5 Barcodes, 6 Variants, 7 Images. Variants, barcodes and images are
/// managed against the saved product, so sections 5–7 are only active in
/// edit mode (create mode collects barcodes locally and passes them to
/// [CatalogService.createProduct]).
///
/// All money is integer paise; text fields are parsed with
/// [parseMoneyToPaise]. Validation errors are shown inline where possible
/// and in an error banner for service errors — never a bare toast.
class ProductFormPage extends ConsumerStatefulWidget {
  /// Null = create a new product; otherwise edit the product with this id.
  final String? productId;

  /// Optional barcode to pre-fill in the barcode section (create mode
  /// only), e.g. from the scanner's unknown-barcode flow.
  final String? initialBarcode;

  const ProductFormPage({super.key, this.productId, this.initialBarcode});

  @override
  ConsumerState<ProductFormPage> createState() => _ProductFormPageState();
}

class _ProductFormPageState extends ConsumerState<ProductFormPage> {
  final _formKey = GlobalKey<FormState>();

  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _skuController = TextEditingController();
  final _costController = TextEditingController();
  final _priceController = TextEditingController();
  final _mrpController = TextEditingController();
  final _reorderController = TextEditingController(text: '0');
  final _hsnController = TextEditingController();
  final _barcodeController = TextEditingController();
  final _newCategoryController = TextEditingController();
  final _newBrandController = TextEditingController();

  String? _categoryId;
  String? _brandId;
  String? _taxProfileId;
  String? _hsnClassificationId;
  String _productType = 'simple';
  String _unit = 'pcs';

  bool _loaded = false;
  bool _saving = false;
  bool _addingBarcode = false;
  String? _error;
  String? _barcodeError;

  /// Barcodes collected locally while creating a product (before it has
  /// an id). Passed to createProduct; the first becomes primary.
  final List<String> _newBarcodes = [];

  bool get _isEdit => widget.productId != null;

  @override
  void initState() {
    super.initState();
    // Pre-fill a scanned unknown barcode in create mode (scanner flow).
    final initial = widget.initialBarcode?.trim();
    if (!_isEdit && initial != null && initial.isNotEmpty) {
      if (validateBarcode(initial) == null) {
        _newBarcodes.add(initial);
      }
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    _skuController.dispose();
    _costController.dispose();
    _priceController.dispose();
    _mrpController.dispose();
    _reorderController.dispose();
    _hsnController.dispose();
    _barcodeController.dispose();
    _newCategoryController.dispose();
    _newBrandController.dispose();
    super.dispose();
  }

  void _populate(Product product) {
    _nameController.text = product.name;
    _descriptionController.text = product.description ?? '';
    _skuController.text = product.sku;
    _costController.text = formatPaiseForInput(product.purchaseCostPaise);
    _priceController.text = formatPaiseForInput(product.sellingPricePaise);
    _mrpController.text = formatPaiseForInput(product.mrpPaise);
    _reorderController.text = '${product.reorderLevel}';
    _hsnController.text = product.hsn ?? '';
    _categoryId = product.categoryId;
    _brandId = product.brandId;
    _taxProfileId = product.taxProfileId;
    _hsnClassificationId = product.hsnClassificationId;
    _productType = product.productType;
    _unit = product.unit;
  }

  int? _parseMoney(TextEditingController controller) {
    return parseMoneyToPaise(controller.text);
  }

  Future<void> _generateSku() async {
    final storeId = ref.read(storeIdProvider).valueOrNull;
    if (storeId == null) {
      setState(
        () => _error = 'Store is not set up yet — cannot generate a SKU.',
      );
      return;
    }
    final categories = ref.read(productCategoriesProvider).valueOrNull ?? [];
    final categoryName = categories
        .where((c) => c.id == _categoryId)
        .map((c) => c.name)
        .firstOrNull;
    final code = categoryName ?? 'GEN';
    try {
      final seq = await ref
          .read(catalogServiceProvider)
          .nextSkuSequence(storeId, code);
      setState(() {
        _skuController.text = generateSku(categoryCode: code, sequence: seq);
        _error = null;
      });
    } on CatalogException catch (e) {
      setState(() => _error = e.message);
    }
  }

  Future<void> _quickAddCategory() async {
    final name = _newCategoryController.text.trim();
    if (name.isEmpty) return;
    try {
      final id = await ref
          .read(taxonomyServiceProvider)
          .createCategory(name: name);
      ref.invalidate(productCategoriesProvider);
      setState(() {
        _categoryId = id;
        _newCategoryController.clear();
        _error = null;
      });
    } on CatalogException catch (e) {
      setState(() => _error = e.message);
    }
  }

  Future<void> _quickAddBrand() async {
    final name = _newBrandController.text.trim();
    if (name.isEmpty) return;
    try {
      final id = await ref
          .read(taxonomyServiceProvider)
          .createBrand(name: name);
      ref.invalidate(productBrandsProvider);
      setState(() {
        _brandId = id;
        _newBrandController.clear();
        _error = null;
      });
    } on CatalogException catch (e) {
      setState(() => _error = e.message);
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final cost = _parseMoney(_costController);
    final price = _parseMoney(_priceController);
    final mrp = _parseMoney(_mrpController);
    final reorder = int.tryParse(_reorderController.text.trim()) ?? -1;
    if (cost == null || price == null || mrp == null || reorder < 0) {
      setState(
        () => _error =
            'Check the pricing fields: amounts need at most two decimals, '
            'and reorder level must be a whole number of 0 or more.',
      );
      return;
    }
    final categories = ref.read(productCategoriesProvider).valueOrNull ?? [];
    final selectedCategory = categories
        .where((c) => c.id == _categoryId)
        .firstOrNull;
    final taxes = ref.read(productTaxProfilesProvider).valueOrNull ?? [];
    final brands = ref.read(productBrandsProvider).valueOrNull ?? [];
    final errors = validateProduct(
      name: _nameController.text,
      sku: _skuController.text,
      purchaseCostPaise: cost,
      sellingPricePaise: price,
      mrpPaise: mrp,
      reorderLevel: reorder,
      unit: _unit,
      hsn: _hsnController.text.isEmpty ? null : _hsnController.text,
      taxProfileExists: _taxProfileId == null
          ? true
          : taxes.any((t) => t.id == _taxProfileId),
      categoryExists: _categoryId == null ? true : selectedCategory != null,
      categoryIsActive: selectedCategory?.isActive ?? true,
      brandExists: _brandId == null
          ? true
          : brands.any((b) => b.id == _brandId),
    );
    if (errors.isNotEmpty) {
      setState(() => _error = errors.join(' '));
      return;
    }
    final input = ProductInput(
      name: _nameController.text,
      description: _descriptionController.text,
      sku: _skuController.text,
      brandId: _brandId,
      categoryId: _categoryId,
      productType: _productType,
      unit: _unit,
      purchaseCostPaise: cost,
      sellingPricePaise: price,
      mrpPaise: mrp,
      taxProfileId: _taxProfileId,
      hsn: _hsnController.text.isEmpty ? null : _hsnController.text,
      hsnClassificationId: _hsnClassificationId,
      reorderLevel: reorder,
      barcodes: _isEdit ? const [] : _newBarcodes,
    );
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (_isEdit) {
        await ref
            .read(catalogServiceProvider)
            .updateProduct(widget.productId!, input);
        refreshProductDetail(ref, widget.productId!);
      } else {
        await ref.read(catalogServiceProvider).createProduct(input);
        refreshCatalog(ref);
      }
      if (mounted) Navigator.of(context).pop(true);
    } on CatalogException catch (e) {
      setState(() {
        _saving = false;
        _error = e.message;
      });
    }
  }

  Future<void> _restoreArchived(Product product) async {
    try {
      await ref.read(catalogServiceProvider).restoreProduct(product.id);
      refreshProductDetail(ref, product.id);
      setState(() => _error = null);
    } on CatalogException catch (e) {
      setState(() => _error = e.message);
    }
  }

  Future<void> _addBarcodeLocal() async {
    final raw = _barcodeController.text.trim();
    final error = validateBarcode(raw);
    if (error != null) {
      setState(() => _barcodeError = error);
      return;
    }
    final normalized = normalizeBarcode(raw);
    if (_newBarcodes.any((b) => normalizeBarcode(b) == normalized)) {
      setState(() => _barcodeError = 'This barcode is already in the list.');
      return;
    }
    setState(() {
      _newBarcodes.add(raw);
      _barcodeController.clear();
      _barcodeError = null;
    });
  }

  Future<void> _addBarcodeSaved() async {
    final raw = _barcodeController.text.trim();
    final error = validateBarcode(raw);
    if (error != null) {
      setState(() => _barcodeError = error);
      return;
    }
    setState(() => _addingBarcode = true);
    try {
      await ref
          .read(barcodeServiceProvider)
          .addBarcode(
            productId: widget.productId!,
            value: raw,
            isPrimary: false,
          );
      ref.invalidate(productBarcodesProvider(widget.productId!));
      setState(() {
        _barcodeController.clear();
        _barcodeError = null;
        _addingBarcode = false;
      });
    } on CatalogException catch (e) {
      setState(() {
        _barcodeError = e.message;
        _addingBarcode = false;
      });
    }
  }

  Future<void> _setPrimaryBarcode(String barcodeId) async {
    try {
      await ref.read(barcodeServiceProvider).setPrimary(barcodeId);
      ref.invalidate(productBarcodesProvider(widget.productId!));
    } on CatalogException catch (e) {
      setState(() => _error = e.message);
    }
  }

  Future<void> _deactivateBarcode(String barcodeId, String value) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Deactivate barcode?'),
        content: Text(
          '"$value" will stop resolving to this product. '
          'The barcode stays in history and can be re-added later.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Deactivate'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await ref.read(barcodeServiceProvider).deactivateBarcode(barcodeId);
      ref.invalidate(productBarcodesProvider(widget.productId!));
    } on CatalogException catch (e) {
      setState(() => _error = e.message);
    }
  }

  Future<void> _pickImage() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      allowMultiple: false,
      dialogTitle: 'Choose a product image',
    );
    final path = result?.files.single.path;
    if (path == null) return;
    try {
      await ref
          .read(productImageServiceProvider)
          .addImage(widget.productId!, File(path));
      refreshProductDetail(ref, widget.productId!);
    } on CatalogException catch (e) {
      setState(() => _error = e.message);
    }
  }

  Future<void> _removeImage(String imageId) async {
    try {
      await ref.read(productImageServiceProvider).removeImage(imageId);
      refreshProductDetail(ref, widget.productId!);
    } on CatalogException catch (e) {
      setState(() => _error = e.message);
    }
  }

  Future<void> _setPrimaryImage(String imageId) async {
    try {
      await ref.read(productImageServiceProvider).setPrimary(imageId);
      refreshProductDetail(ref, widget.productId!);
    } on CatalogException catch (e) {
      setState(() => _error = e.message);
    }
  }

  Future<void> _openVariantDialog({ProductVariant? variant}) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) =>
          _VariantDialog(productId: widget.productId!, variant: variant),
    );
    if (saved == true) {
      ref.invalidate(productVariantsProvider(widget.productId!));
      refreshCatalog(ref);
    }
  }

  Future<void> _archiveVariant(ProductVariant variant) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Archive variant?'),
        content: Text(
          '"${variant.name}" will be archived and its barcodes '
          'deactivated. The variant itself is never deleted.',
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
      await ref.read(catalogServiceProvider).archiveVariant(variant.id);
      ref.invalidate(productVariantsProvider(widget.productId!));
    } on CatalogException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final productAsync = _isEdit
        ? ref.watch(productDetailProvider(widget.productId!))
        : const AsyncValue<Product?>.data(null);

    return Scaffold(
      appBar: AppBar(title: Text(_isEdit ? 'Edit product' : 'Add product')),
      body: _isEdit
          ? productAsync.when(
              data: (product) {
                if (product == null) {
                  return const ErrorState(message: 'Product not found.');
                }
                if (!_loaded) {
                  _loaded = true;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) setState(() => _populate(product));
                  });
                }
                return _buildForm(context, product);
              },
              loading: () => const LoadingState(message: 'Loading product…'),
              error: (error, _) =>
                  ErrorState(message: 'Could not load product: $error'),
            )
          : _buildForm(context, null),
    );
  }

  Widget _buildForm(BuildContext context, Product? product) {
    final isArchived = product != null && !product.isActive;
    final categories = ref.watch(productCategoriesProvider);
    final brands = ref.watch(productBrandsProvider);
    final taxes = ref.watch(productTaxProfilesProvider);
    final hsnList = ref.watch(productHsnProvider);

    return Form(
      key: _formKey,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.pagePaddingDesktop),
        child: Center(
          child: SizedBox(
            width: 900,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (isArchived)
                  Container(
                    margin: const EdgeInsets.only(bottom: AppSpacing.lg),
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: AppColors.warning.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(AppRadii.md),
                      border: Border.all(
                        color: AppColors.warning.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.archive_outlined,
                          color: AppColors.warning,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        const Expanded(
                          child: Text(
                            'This product is archived. Archived products '
                            'cannot be sold. Restore it to edit it again.',
                            style: AppText.bodySmall,
                          ),
                        ),
                        AppButton(
                          label: 'Restore',
                          kind: AppButtonKind.secondary,
                          onPressed: () => _restoreArchived(product),
                        ),
                      ],
                    ),
                  ),
                if (_error != null)
                  Container(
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
                _SectionCard(
                  title: '1. Basic information',
                  children: [
                    AppTextField(
                      controller: _nameController,
                      label: 'Product name *',
                      hint: 'e.g. Tata Salt 1 kg',
                      validator: (v) => v == null || v.trim().isEmpty
                          ? 'Product name cannot be empty.'
                          : null,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppTextField(
                      controller: _descriptionController,
                      label: 'Description',
                      hint: 'Short description shown on the product',
                      maxLines: 3,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: AppTextField(
                            controller: _skuController,
                            label: 'SKU *',
                            hint: 'e.g. TATA-SALT-1KG',
                            validator: (v) => validateSku(v ?? ''),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.sm),
                          child: AppButton(
                            label: 'Generate',
                            kind: AppButtonKind.secondary,
                            icon: Icons.auto_awesome_outlined,
                            onPressed: _generateSku,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Row(
                      children: [
                        Expanded(
                          child: _Dropdown<String>(
                            label: 'Product type',
                            value: _productType,
                            items: const [
                              DropdownMenuItem(
                                value: 'simple',
                                child: Text('Simple product'),
                              ),
                              DropdownMenuItem(
                                value: 'variable',
                                child: Text('Variable product (has variants)'),
                              ),
                            ],
                            onChanged: (v) =>
                                setState(() => _productType = v ?? 'simple'),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: _Dropdown<String>(
                            label: 'Unit of measurement',
                            value: _unit,
                            items: [
                              for (final u in kUnits)
                                DropdownMenuItem(
                                  value: u,
                                  child: Text(unitLabel(u)),
                                ),
                            ],
                            onChanged: (v) =>
                                setState(() => _unit = v ?? 'pcs'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                _SectionCard(
                  title: '2. Classification',
                  children: [
                    categories.when(
                      data: (list) => _Dropdown<String?>(
                        label: 'Category',
                        value: _categoryId,
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('No category'),
                          ),
                          for (final c in list)
                            DropdownMenuItem<String?>(
                              value: c.id,
                              child: Text(
                                c.name,
                                style: c.isActive
                                    ? null
                                    : const TextStyle(
                                        decoration: TextDecoration.lineThrough,
                                      ),
                              ),
                            ),
                        ],
                        onChanged: (v) => setState(() => _categoryId = v),
                      ),
                      loading: () =>
                          const LoadingState(message: 'Loading categories…'),
                      error: (_, _) => const Text('Could not load categories.'),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Row(
                      children: [
                        Expanded(
                          child: AppTextField(
                            controller: _newCategoryController,
                            label: 'New category (quick add)',
                            hint: 'Category name',
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.sm),
                          child: AppButton(
                            label: 'Add category',
                            kind: AppButtonKind.secondary,
                            onPressed: _quickAddCategory,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    brands.when(
                      data: (list) => _Dropdown<String?>(
                        label: 'Brand',
                        value: _brandId,
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('No brand'),
                          ),
                          for (final b in list)
                            DropdownMenuItem<String?>(
                              value: b.id,
                              child: Text(b.name),
                            ),
                        ],
                        onChanged: (v) => setState(() => _brandId = v),
                      ),
                      loading: () =>
                          const LoadingState(message: 'Loading brands…'),
                      error: (_, _) => const Text('Could not load brands.'),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Row(
                      children: [
                        Expanded(
                          child: AppTextField(
                            controller: _newBrandController,
                            label: 'New brand (quick add)',
                            hint: 'Brand name',
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.sm),
                          child: AppButton(
                            label: 'Add brand',
                            kind: AppButtonKind.secondary,
                            onPressed: _quickAddBrand,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                _SectionCard(
                  title: '3. Pricing',
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: AppTextField(
                            controller: _costController,
                            label: 'Purchase cost (₹) *',
                            hint: '0.00',
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            validator: _moneyValidator,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: AppTextField(
                            controller: _priceController,
                            label: 'Selling price (₹) *',
                            hint: '0.00',
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            validator: _moneyValidator,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: AppTextField(
                            controller: _mrpController,
                            label: 'MRP (₹) *',
                            hint: '0.00',
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            validator: _moneyValidator,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppTextField(
                      controller: _reorderController,
                      label: 'Reorder level (units)',
                      hint: '0',
                      keyboardType: TextInputType.number,
                      validator: (v) {
                        final n = int.tryParse(v?.trim() ?? '');
                        if (n == null || n < 0) {
                          return 'Reorder level must be 0 or more.';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    const Text(
                      'All amounts are stored as integer paise — never as '
                      'floating point.',
                      style: AppText.caption,
                    ),
                  ],
                ),
                _SectionCard(
                  title: '4. Tax & HSN',
                  children: [
                    taxes.when(
                      data: (list) => _Dropdown<String?>(
                        label: 'GST tax profile',
                        value: _taxProfileId,
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('No tax profile'),
                          ),
                          for (final t in list)
                            DropdownMenuItem<String?>(
                              value: t.id,
                              child: Text(
                                '${t.name} (${t.rateBps ~/ 100}%)'
                                '${t.isInclusive ? ' — inclusive' : ' — exclusive'}',
                              ),
                            ),
                        ],
                        onChanged: (v) => setState(() => _taxProfileId = v),
                      ),
                      loading: () =>
                          const LoadingState(message: 'Loading tax profiles…'),
                      error: (_, _) =>
                          const Text('Could not load tax profiles.'),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppTextField(
                      controller: _hsnController,
                      label: 'HSN / SAC code',
                      hint: 'e.g. 1006',
                      keyboardType: TextInputType.number,
                      validator: (v) {
                        final text = v ?? '';
                        return text.trim().isEmpty ? null : validateHsn(text);
                      },
                    ),
                    const SizedBox(height: AppSpacing.md),
                    hsnList.when(
                      data: (list) => _Dropdown<String?>(
                        label: 'HSN classification (optional)',
                        value: _hsnClassificationId,
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('None'),
                          ),
                          for (final h in list)
                            DropdownMenuItem<String?>(
                              value: h.id,
                              child: Text('${h.code} — ${h.type}'),
                            ),
                        ],
                        onChanged: (v) =>
                            setState(() => _hsnClassificationId = v),
                      ),
                      loading: () => const SizedBox.shrink(),
                      error: (_, _) => const SizedBox.shrink(),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    const Text(
                      'HSN classifications are managed from the HSN & Tax '
                      'screen. Tax rates are data, not hard-coded law — '
                      'verify them with your tax professional.',
                      style: AppText.caption,
                    ),
                  ],
                ),
                _SectionCard(
                  title: '5. Barcode management',
                  children: [
                    if (!_isEdit) ...[
                      Row(
                        children: [
                          Expanded(
                            child: AppTextField(
                              controller: _barcodeController,
                              label: 'Add barcode',
                              hint: 'Scan or type a barcode, then Add',
                              keyboardType: TextInputType.number,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.md),
                          Padding(
                            padding: const EdgeInsets.only(top: AppSpacing.sm),
                            child: AppButton(
                              label: 'Add',
                              kind: AppButtonKind.secondary,
                              onPressed: _addBarcodeLocal,
                            ),
                          ),
                        ],
                      ),
                      if (_barcodeError != null)
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.sm),
                          child: Text(
                            _barcodeError!,
                            style: AppText.bodySmall.copyWith(
                              color: AppColors.danger,
                            ),
                          ),
                        ),
                      const SizedBox(height: AppSpacing.sm),
                      if (_newBarcodes.isEmpty)
                        const Text(
                          'No barcodes yet. The first barcode becomes '
                          'the primary barcode.',
                          style: AppText.caption,
                        )
                      else
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.sm,
                          children: [
                            for (var i = 0; i < _newBarcodes.length; i++)
                              Chip(
                                label: Text(_newBarcodes[i]),
                                deleteIcon: const Icon(Icons.close, size: 16),
                                onDeleted: () =>
                                    setState(() => _newBarcodes.removeAt(i)),
                              ),
                          ],
                        ),
                    ] else
                      _SavedBarcodesSection(
                        productId: widget.productId!,
                        barcodeController: _barcodeController,
                        barcodeError: _barcodeError,
                        adding: _addingBarcode,
                        onAdd: _addBarcodeSaved,
                        onSetPrimary: _setPrimaryBarcode,
                        onDeactivate: _deactivateBarcode,
                      ),
                  ],
                ),
                _SectionCard(
                  title: '6. Variants',
                  children: [
                    if (!_isEdit)
                      const Text(
                        'Save the product first, then add variants '
                        '(sizes, colours, …) with their own SKU, prices '
                        'and optional barcode.',
                        style: AppText.bodySmall,
                      )
                    else
                      _VariantsSection(
                        productId: widget.productId!,
                        onAdd: () => _openVariantDialog(),
                        onEdit: (v) => _openVariantDialog(variant: v),
                        onArchive: _archiveVariant,
                      ),
                  ],
                ),
                _SectionCard(
                  title: '7. Product images',
                  children: [
                    if (!_isEdit)
                      const Text(
                        'Save the product first, then add images. Images '
                        'are stored in the app data directory (JPG, PNG, '
                        'WebP, up to 5 MB) and never uploaded anywhere.',
                        style: AppText.bodySmall,
                      )
                    else
                      _ImagesSection(
                        productId: widget.productId!,
                        onPick: _pickImage,
                        onRemove: _removeImage,
                        onSetPrimary: _setPrimaryImage,
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                Row(
                  children: [
                    AppButton(
                      label: 'Cancel',
                      kind: AppButtonKind.secondary,
                      onPressed: () => Navigator.of(context).pop(false),
                    ),
                    const Spacer(),
                    AppButton(
                      label: _isEdit ? 'Save changes' : 'Create product',
                      icon: Icons.check,
                      isLoading: _saving,
                      onPressed: (isArchived || _saving) ? null : _save,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xxl),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String? _moneyValidator(String? value) {
    final parsed = parseMoneyToPaise(value ?? '');
    if (parsed == null) return 'Enter a valid amount (e.g. 123.45).';
    if (parsed < 0) return 'Amount cannot be negative.';
    return null;
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const _SectionCard({required this.title, required this.children});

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
            ...children,
          ],
        ),
      ),
    );
  }
}

class _Dropdown<T> extends StatelessWidget {
  final String label;
  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;

  const _Dropdown({
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return InputDecorator(
      decoration: InputDecoration(labelText: label),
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

/// Barcode list for a saved product (edit mode).
class _SavedBarcodesSection extends ConsumerWidget {
  final String productId;
  final TextEditingController barcodeController;
  final String? barcodeError;
  final bool adding;
  final VoidCallback onAdd;
  final void Function(String barcodeId) onSetPrimary;
  final void Function(String barcodeId, String value) onDeactivate;

  const _SavedBarcodesSection({
    required this.productId,
    required this.barcodeController,
    required this.barcodeError,
    required this.adding,
    required this.onAdd,
    required this.onSetPrimary,
    required this.onDeactivate,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final barcodes = ref.watch(productBarcodesProvider(productId));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: AppTextField(
                controller: barcodeController,
                label: 'Add barcode',
                hint: 'Scan or type a barcode, then Add',
                keyboardType: TextInputType.number,
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: AppButton(
                label: 'Add',
                kind: AppButtonKind.secondary,
                isLoading: adding,
                onPressed: onAdd,
              ),
            ),
          ],
        ),
        if (barcodeError != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Text(
              barcodeError!,
              style: AppText.bodySmall.copyWith(color: AppColors.danger),
            ),
          ),
        const SizedBox(height: AppSpacing.md),
        barcodes.when(
          data: (list) {
            if (list.isEmpty) {
              return const Text(
                'No barcodes yet. The first barcode added becomes primary.',
                style: AppText.caption,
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
                      '${barcode.isActive ? '' : ' · deactivated'}',
                      style: AppText.caption,
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (barcode.isPrimary)
                          const StatusChip(
                            label: 'Primary',
                            color: AppColors.accent,
                          )
                        else if (barcode.isActive)
                          TextButton(
                            onPressed: () => onSetPrimary(barcode.id),
                            child: const Text('Set primary'),
                          ),
                        if (barcode.isActive)
                          IconButton(
                            icon: const Icon(Icons.block_outlined),
                            tooltip: 'Deactivate barcode',
                            onPressed: () =>
                                onDeactivate(barcode.id, barcode.barcode),
                          ),
                      ],
                    ),
                  ),
              ],
            );
          },
          loading: () => const LoadingState(message: 'Loading barcodes…'),
          error: (_, _) => const Text('Could not load barcodes.'),
        ),
      ],
    );
  }
}

/// Variant list for a saved product (edit mode).
class _VariantsSection extends ConsumerWidget {
  final String productId;
  final VoidCallback onAdd;
  final void Function(ProductVariant variant) onEdit;
  final void Function(ProductVariant variant) onArchive;

  const _VariantsSection({
    required this.productId,
    required this.onAdd,
    required this.onEdit,
    required this.onArchive,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final variants = ref.watch(productVariantsProvider(productId));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Variants share the product but have their own SKU, '
                'prices and optional barcode. Variant stock is managed '
                'in the inventory phase, not here.',
                style: AppText.caption,
              ),
            ),
            AppButton(
              label: 'Add variant',
              kind: AppButtonKind.secondary,
              icon: Icons.add,
              onPressed: onAdd,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        variants.when(
          data: (list) {
            if (list.isEmpty) {
              return const Text('No variants yet.', style: AppText.caption);
            }
            return Column(
              children: [
                for (final variant in list)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(variant.name),
                    subtitle: Text(
                      '${variant.sku} · '
                      '${_attributesLabel(variant.attributesJson)} · '
                      '${Money(variant.sellingPricePaise).format()}',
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
                        IconButton(
                          icon: const Icon(Icons.edit_outlined),
                          tooltip: 'Edit variant',
                          onPressed: variant.isActive
                              ? () => onEdit(variant)
                              : null,
                        ),
                        if (variant.isActive)
                          IconButton(
                            icon: const Icon(Icons.archive_outlined),
                            tooltip: 'Archive variant',
                            onPressed: () => onArchive(variant),
                          ),
                      ],
                    ),
                  ),
              ],
            );
          },
          loading: () => const LoadingState(message: 'Loading variants…'),
          error: (_, _) => const Text('Could not load variants.'),
        ),
      ],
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

/// Image list for a saved product (edit mode).
class _ImagesSection extends ConsumerWidget {
  final String productId;
  final VoidCallback onPick;
  final void Function(String imageId) onRemove;
  final void Function(String imageId) onSetPrimary;

  const _ImagesSection({
    required this.productId,
    required this.onPick,
    required this.onRemove,
    required this.onSetPrimary,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final images = ref.watch(productImagesProvider(productId));
    final imageService = ref.watch(productImageServiceProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppButton(
          label: 'Choose image',
          kind: AppButtonKind.secondary,
          icon: Icons.image_outlined,
          onPressed: onPick,
        ),
        const SizedBox(height: AppSpacing.sm),
        const Text(
          'JPG, PNG or WebP, up to 5 MB. The first image becomes the '
          'primary image. Files stay in the app data directory.',
          style: AppText.caption,
        ),
        const SizedBox(height: AppSpacing.md),
        images.when(
          data: (list) {
            if (list.isEmpty) {
              return const Text(
                'No images yet — products without a photo show a '
                'placeholder.',
                style: AppText.caption,
              );
            }
            return Column(
              children: [
                for (final image in list)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: FutureBuilder<File?>(
                      future: imageService.fileFor(image),
                      builder: (context, snapshot) {
                        final file = snapshot.data;
                        if (file == null) {
                          return const SizedBox(
                            width: 56,
                            height: 56,
                            child: Icon(Icons.broken_image_outlined),
                          );
                        }
                        return ClipRRect(
                          borderRadius: BorderRadius.circular(AppRadii.sm),
                          child: Image.file(
                            file,
                            width: 56,
                            height: 56,
                            fit: BoxFit.cover,
                          ),
                        );
                      },
                    ),
                    title: Text(image.fileName),
                    subtitle: image.isPrimary
                        ? const Text('Primary image', style: AppText.caption)
                        : null,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!image.isPrimary)
                          TextButton(
                            onPressed: () => onSetPrimary(image.id),
                            child: const Text('Set primary'),
                          ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline),
                          tooltip: 'Remove image',
                          onPressed: () => onRemove(image.id),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
          loading: () => const LoadingState(message: 'Loading images…'),
          error: (_, _) => const Text('Could not load images.'),
        ),
      ],
    );
  }
}

/// Add / edit variant dialog.
class _VariantDialog extends ConsumerStatefulWidget {
  final String productId;
  final ProductVariant? variant;

  const _VariantDialog({required this.productId, this.variant});

  @override
  ConsumerState<_VariantDialog> createState() => _VariantDialogState();
}

class _VariantDialogState extends ConsumerState<_VariantDialog> {
  final _nameController = TextEditingController();
  final _skuController = TextEditingController();
  final _costController = TextEditingController(text: '0.00');
  final _priceController = TextEditingController();
  final _mrpController = TextEditingController(text: '0.00');
  final _barcodeController = TextEditingController();
  final _attributeRows =
      <({TextEditingController name, TextEditingController value})>[];
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final variant = widget.variant;
    if (variant != null) {
      _nameController.text = variant.name;
      _skuController.text = variant.sku;
      _costController.text = formatPaiseForInput(variant.purchaseCostPaise);
      _priceController.text = formatPaiseForInput(variant.sellingPricePaise);
      _mrpController.text = formatPaiseForInput(variant.mrpPaise);
      try {
        final decoded = jsonDecode(variant.attributesJson) as List<dynamic>;
        for (final raw in decoded) {
          final attr = VariantAttribute.fromJson(raw as Map<String, dynamic>);
          _attributeRows.add((
            name: TextEditingController(text: attr.name),
            value: TextEditingController(text: attr.value),
          ));
        }
      } catch (_) {
        // Keep an empty attribute list on malformed stored JSON.
      }
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _skuController.dispose();
    _costController.dispose();
    _priceController.dispose();
    _mrpController.dispose();
    _barcodeController.dispose();
    for (final row in _attributeRows) {
      row.name.dispose();
      row.value.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final cost = parseMoneyToPaise(_costController.text) ?? -1;
    final price = parseMoneyToPaise(_priceController.text);
    final mrp = parseMoneyToPaise(_mrpController.text) ?? -1;
    if (price == null) {
      setState(() => _error = 'Enter a valid selling price (e.g. 123.45).');
      return;
    }
    final attributes = _attributeRows
        .map(
          (r) => VariantAttribute(
            name: r.name.text.trim(),
            value: r.value.text.trim(),
          ),
        )
        .toList();
    final errors = validateVariant(
      name: _nameController.text,
      sku: _skuController.text,
      sellingPricePaise: price,
      purchaseCostPaise: cost,
      mrpPaise: mrp,
      attributes: attributes,
    );
    if (errors.isNotEmpty) {
      setState(() => _error = errors.join(' '));
      return;
    }
    final barcode = _barcodeController.text.trim();
    if (barcode.isNotEmpty) {
      final barcodeError = validateBarcode(barcode);
      if (barcodeError != null) {
        setState(() => _error = 'Barcode: $barcodeError');
        return;
      }
    }
    final input = VariantInput(
      name: _nameController.text,
      sku: _skuController.text,
      attributes: attributes,
      purchaseCostPaise: cost,
      sellingPricePaise: price,
      mrpPaise: mrp,
      barcode: barcode.isEmpty ? null : barcode,
    );
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final service = ref.read(catalogServiceProvider);
      if (widget.variant != null) {
        await service.updateVariant(widget.variant!.id, input);
      } else {
        await service.createVariant(widget.productId, input);
      }
      if (mounted) Navigator.of(context).pop(true);
    } on CatalogException catch (e) {
      setState(() {
        _saving = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.variant != null;
    return AlertDialog(
      title: Text(isEdit ? 'Edit variant' : 'Add variant'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_error != null)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: AppSpacing.md),
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: AppColors.danger.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(AppRadii.md),
                  ),
                  child: Text(_error!, style: AppText.bodySmall),
                ),
              AppTextField(
                controller: _nameController,
                label: 'Variant name *',
                hint: 'e.g. Large / Black',
              ),
              const SizedBox(height: AppSpacing.md),
              AppTextField(
                controller: _skuController,
                label: 'Variant SKU *',
                hint: 'Unique within the store',
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: AppTextField(
                      controller: _costController,
                      label: 'Cost (₹)',
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: AppTextField(
                      controller: _priceController,
                      label: 'Price (₹) *',
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: AppTextField(
                      controller: _mrpController,
                      label: 'MRP (₹)',
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              Row(
                children: [
                  const Expanded(child: Text('Attributes', style: AppText.h3)),
                  TextButton.icon(
                    onPressed: () => setState(
                      () => _attributeRows.add((
                        name: TextEditingController(),
                        value: TextEditingController(),
                      )),
                    ),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add attribute'),
                  ),
                ],
              ),
              for (var i = 0; i < _attributeRows.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: Row(
                    children: [
                      Expanded(
                        child: AppTextField(
                          controller: _attributeRows[i].name,
                          label: 'Name',
                          hint: 'e.g. Size',
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: AppTextField(
                          controller: _attributeRows[i].value,
                          label: 'Value',
                          hint: 'e.g. Large',
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        tooltip: 'Remove attribute',
                        onPressed: () => setState(() {
                          _attributeRows[i].name.dispose();
                          _attributeRows[i].value.dispose();
                          _attributeRows.removeAt(i);
                        }),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: AppSpacing.md),
              AppTextField(
                controller: _barcodeController,
                label: 'Variant barcode (optional)',
                hint: 'Only for new variants',
                keyboardType: TextInputType.number,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        AppButton(
          label: isEdit ? 'Save variant' : 'Add variant',
          isLoading: _saving,
          onPressed: _save,
        ),
      ],
    );
  }
}
