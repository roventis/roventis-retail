import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme/tokens.dart';
import '../../core/catalog/validation.dart';
import '../../core/database/app_database.dart';
import '../../shared/widgets/app_widgets.dart';
import '../catalog/catalog_service.dart';
import '../catalog/taxonomy_service.dart';

enum _StatusFilter { all, active, archived }

class _BrandData {
  final List<Brand> brands;
  final Map<String, int> productCounts;
  const _BrandData(this.brands, this.productCounts);
}

/// Brand management: searchable table with product counts, create/edit,
/// archive/restore. All writes go through [TaxonomyService]; the service's
/// [CatalogException] messages are surfaced to the user.
class BrandsPage extends ConsumerStatefulWidget {
  const BrandsPage({super.key});

  @override
  ConsumerState<BrandsPage> createState() => _BrandsPageState();
}

class _BrandsPageState extends ConsumerState<BrandsPage> {
  final _searchController = TextEditingController();
  String _query = '';
  _StatusFilter _filter = _StatusFilter.active;
  late Future<_BrandData> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  TaxonomyService get _service => TaxonomyService(ref.read(databaseProvider));

  Future<_BrandData> _load() async {
    final db = ref.read(databaseProvider);
    final brands = await db.getAllBrands();
    final counts = await db.productCountByBrand();
    return _BrandData(brands, counts);
  }

  void _reload() {
    setState(() {
      _future = _load();
    });
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: AppColors.danger),
    );
  }

  void _showOk(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: AppColors.success),
    );
  }

  Future<void> _openDialog({Brand? brand}) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => _BrandDialog(service: _service, brand: brand),
    );
    if (saved == true) {
      _showOk(brand == null ? 'Brand created.' : 'Brand updated.');
      _reload();
    }
  }

  Future<void> _archive(Brand brand) async {
    try {
      await _service.archiveBrand(brand.id);
      _showOk('Brand "${brand.name}" archived.');
      _reload();
    } on CatalogException catch (e) {
      _showError(e.message);
    }
  }

  Future<void> _restore(Brand brand) async {
    try {
      await _service.restoreBrand(brand.id);
      _showOk('Brand "${brand.name}" restored.');
      _reload();
    } on CatalogException catch (e) {
      _showError(e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Brands')),
      body: Padding(
        padding: const EdgeInsets.all(AppSpacing.pagePaddingDesktop),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(child: Text('Brands', style: AppText.h1)),
                AppButton(
                  label: 'Add brand',
                  icon: Icons.add,
                  onPressed: () => _openDialog(),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            const Text(
              'Brand names are normalised (case and extra spaces ignored) '
              'so the same brand cannot be added twice. Brands used by '
              'active products cannot be archived.',
              style: AppText.bodySmall,
            ),
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                Expanded(
                  child: SearchField(
                    controller: _searchController,
                    hint: 'Search brands…',
                    onChanged: (value) =>
                        setState(() => _query = value.trim().toLowerCase()),
                  ),
                ),
                const SizedBox(width: AppSpacing.lg),
                ChoiceChip(
                  label: const Text('Active'),
                  selected: _filter == _StatusFilter.active,
                  onSelected: (_) =>
                      setState(() => _filter = _StatusFilter.active),
                ),
                const SizedBox(width: AppSpacing.sm),
                ChoiceChip(
                  label: const Text('Archived'),
                  selected: _filter == _StatusFilter.archived,
                  onSelected: (_) =>
                      setState(() => _filter = _StatusFilter.archived),
                ),
                const SizedBox(width: AppSpacing.sm),
                ChoiceChip(
                  label: const Text('All'),
                  selected: _filter == _StatusFilter.all,
                  onSelected: (_) =>
                      setState(() => _filter = _StatusFilter.all),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            Expanded(
              child: FutureBuilder<_BrandData>(
                future: _future,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const LoadingState(message: 'Loading brands…');
                  }
                  if (snapshot.hasError) {
                    return ErrorState(
                      message: snapshot.error.toString(),
                      onRetry: _reload,
                    );
                  }
                  final data = snapshot.data!;
                  final visible = data.brands.where((b) {
                    if (_filter == _StatusFilter.active && !b.isActive) {
                      return false;
                    }
                    if (_filter == _StatusFilter.archived && b.isActive) {
                      return false;
                    }
                    if (_query.isEmpty) return true;
                    return b.name.toLowerCase().contains(_query) ||
                        (b.description ?? '').toLowerCase().contains(_query);
                  }).toList();
                  if (visible.isEmpty) {
                    return EmptyState(
                      icon: Icons.branding_watermark_outlined,
                      title: 'No brands found',
                      message: _query.isEmpty
                          ? 'Add your first brand.'
                          : 'No brands match "$_query".',
                      actionLabel: 'Add brand',
                      onAction: () => _openDialog(),
                    );
                  }
                  return Card(
                    child: SingleChildScrollView(
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('Brand')),
                          DataColumn(label: Text('Description')),
                          DataColumn(label: Text('Products'), numeric: true),
                          DataColumn(label: Text('Status')),
                          DataColumn(label: Text('Actions')),
                        ],
                        rows: [
                          for (final brand in visible)
                            DataRow(
                              cells: [
                                DataCell(Text(brand.name, style: AppText.h3)),
                                DataCell(
                                  Text(
                                    brand.description ?? '—',
                                    style: AppText.bodySmall,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                DataCell(
                                  Text('${data.productCounts[brand.id] ?? 0}'),
                                ),
                                DataCell(
                                  StatusChip(
                                    label: brand.isActive
                                        ? 'Active'
                                        : 'Archived',
                                    color: brand.isActive
                                        ? AppColors.success
                                        : AppColors.warning,
                                  ),
                                ),
                                DataCell(
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        icon: const Icon(Icons.edit_outlined),
                                        tooltip: 'Edit brand',
                                        onPressed: () =>
                                            _openDialog(brand: brand),
                                      ),
                                      IconButton(
                                        icon: Icon(
                                          brand.isActive
                                              ? Icons.archive_outlined
                                              : Icons.unarchive_outlined,
                                        ),
                                        tooltip: brand.isActive
                                            ? 'Archive brand'
                                            : 'Restore brand',
                                        onPressed: brand.isActive
                                            ? () => _archive(brand)
                                            : () => _restore(brand),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Create/edit dialog. Service errors (e.g. duplicate normalised name) are
/// shown inline in the dialog.
class _BrandDialog extends StatefulWidget {
  final TaxonomyService service;
  final Brand? brand;

  const _BrandDialog({required this.service, this.brand});

  @override
  State<_BrandDialog> createState() => _BrandDialogState();
}

class _BrandDialogState extends State<_BrandDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _descriptionController;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.brand?.name ?? '');
    _descriptionController = TextEditingController(
      text: widget.brand?.description ?? '',
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final name = _nameController.text.trim();
      final description = _descriptionController.text.trim();
      if (widget.brand == null) {
        await widget.service.createBrand(
          name: name,
          description: description.isEmpty ? null : description,
        );
      } else {
        await widget.service.updateBrand(
          id: widget.brand!.id,
          name: name,
          description: description.isEmpty ? null : description,
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } on CatalogException catch (e) {
      setState(() {
        _error = e.message;
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.brand != null;
    return AlertDialog(
      title: Text(isEditing ? 'Edit brand' : 'Add brand'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppTextField(
                  controller: _nameController,
                  label: 'Brand name',
                  hint: 'e.g. Tata',
                  autofocus: true,
                  validator: (value) {
                    final errors = validateBrand(name: value ?? '');
                    return errors.isEmpty ? null : errors.first;
                  },
                ),
                const SizedBox(height: AppSpacing.lg),
                AppTextField(
                  controller: _descriptionController,
                  label: 'Description',
                  hint: 'Optional description',
                  maxLines: 2,
                ),
                if (_error != null) ...[
                  const SizedBox(height: AppSpacing.lg),
                  Text(
                    _error!,
                    style: AppText.bodySmall.copyWith(color: AppColors.danger),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        AppButton(
          label: isEditing ? 'Save changes' : 'Create brand',
          onPressed: _saving ? null : _save,
          isLoading: _saving,
        ),
      ],
    );
  }
}
