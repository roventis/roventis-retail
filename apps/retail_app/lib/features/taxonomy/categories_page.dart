import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme/tokens.dart';
import '../../core/catalog/validation.dart';
import '../../core/database/app_database.dart';
import '../../shared/widgets/app_widgets.dart';
import '../catalog/catalog_service.dart';
import '../catalog/taxonomy_service.dart';

/// Maps the icon name stored on a category (e.g. 'shopping_basket') to a
/// Material icon. Unknown names fall back to a generic category icon.
IconData categoryIcon(String? name) {
  switch (name?.trim().toLowerCase()) {
    case 'shopping_basket':
      return Icons.shopping_basket;
    case 'local_drink':
      return Icons.local_drink;
    case 'spa':
      return Icons.spa;
    case 'home':
      return Icons.home;
    case 'store':
      return Icons.store;
    case 'shopping_cart':
      return Icons.shopping_cart;
    case 'fastfood':
      return Icons.fastfood;
    case 'checkroom':
      return Icons.checkroom;
    case 'devices':
      return Icons.devices;
    case 'grocery':
      return Icons.local_grocery_store;
    case 'beverages':
      return Icons.local_cafe;
    case 'personal_care':
      return Icons.health_and_safety;
    case 'household':
      return Icons.cleaning_services;
    default:
      return Icons.category;
  }
}

enum _StatusFilter { all, active, archived }

class _CategoryData {
  final List<Category> categories;
  final Map<String, int> productCounts;
  const _CategoryData(this.categories, this.productCounts);
}

/// Category management: hierarchy tree, search, create/edit, archive/restore.
/// All writes go through [TaxonomyService]; the service's [CatalogException]
/// messages are surfaced to the user.
class CategoriesPage extends ConsumerStatefulWidget {
  const CategoriesPage({super.key});

  @override
  ConsumerState<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends ConsumerState<CategoriesPage> {
  final _searchController = TextEditingController();
  String _query = '';
  _StatusFilter _filter = _StatusFilter.active;
  final Set<String> _collapsed = {};
  late Future<_CategoryData> _future;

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

  Future<_CategoryData> _load() async {
    final db = ref.read(databaseProvider);
    final categories = await db.getAllCategories();
    final counts = await db.productCountByCategory();
    return _CategoryData(categories, counts);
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

  Future<void> _openDialog({Category? category}) async {
    final data = await _future;
    if (!mounted) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => _CategoryDialog(
        service: _service,
        allCategories: data.categories,
        category: category,
      ),
    );
    if (saved == true) {
      _showOk(category == null ? 'Category created.' : 'Category updated.');
      _reload();
    }
  }

  Future<void> _archive(Category category) async {
    try {
      await _service.archiveCategory(category.id);
      _showOk('Category "${category.name}" archived.');
      _reload();
    } on CatalogException catch (e) {
      _showError(e.message);
    }
  }

  Future<void> _restore(Category category) async {
    try {
      await _service.restoreCategory(category.id);
      _showOk('Category "${category.name}" restored.');
      _reload();
    } on CatalogException catch (e) {
      _showError(e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Categories')),
      body: Padding(
        padding: const EdgeInsets.all(AppSpacing.pagePaddingDesktop),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text('Product categories', style: AppText.h1),
                ),
                AppButton(
                  label: 'Add category',
                  icon: Icons.add,
                  onPressed: () => _openDialog(),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            const Text(
              'Organise products into a hierarchy. Categories with active '
              'products or sub-categories cannot be archived.',
              style: AppText.bodySmall,
            ),
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                Expanded(
                  child: SearchField(
                    controller: _searchController,
                    hint: 'Search categories…',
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
              child: FutureBuilder<_CategoryData>(
                future: _future,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const LoadingState(message: 'Loading categories…');
                  }
                  if (snapshot.hasError) {
                    return ErrorState(
                      message: snapshot.error.toString(),
                      onRetry: _reload,
                    );
                  }
                  final data = snapshot.data!;
                  final visible = data.categories.where((c) {
                    if (_filter == _StatusFilter.active && !c.isActive) {
                      return false;
                    }
                    if (_filter == _StatusFilter.archived && c.isActive) {
                      return false;
                    }
                    if (_query.isEmpty) return true;
                    return c.name.toLowerCase().contains(_query) ||
                        (c.description ?? '').toLowerCase().contains(_query);
                  }).toList();
                  if (visible.isEmpty) {
                    return EmptyState(
                      icon: Icons.category_outlined,
                      title: 'No categories found',
                      message: _query.isEmpty
                          ? 'Add your first category to organise products.'
                          : 'No categories match "$_query".',
                      actionLabel: 'Add category',
                      onAction: () => _openDialog(),
                    );
                  }
                  if (_query.isNotEmpty) {
                    // Search results are a flat list (hierarchy is hidden
                    // while filtering).
                    return ListView(
                      children: [
                        for (final c in visible)
                          _CategoryRow(
                            category: c,
                            depth: 0,
                            hasChildren: false,
                            expanded: false,
                            onToggle: null,
                            productCount: data.productCounts[c.id] ?? 0,
                            onEdit: () => _openDialog(category: c),
                            onArchive: () => _archive(c),
                            onRestore: () => _restore(c),
                          ),
                      ],
                    );
                  }
                  final byParent = <String?, List<Category>>{};
                  for (final c in visible) {
                    byParent.putIfAbsent(c.parentId, () => []).add(c);
                  }
                  return Card(
                    child: ListView(
                      children: _buildTree(
                        byParent,
                        null,
                        0,
                        data.productCounts,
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

  List<Widget> _buildTree(
    Map<String?, List<Category>> byParent,
    String? parentId,
    int depth,
    Map<String, int> counts,
  ) {
    final children = byParent[parentId] ?? const <Category>[];
    final rows = <Widget>[];
    for (final child in children) {
      final grandchildren = byParent[child.id] ?? const <Category>[];
      final expanded = !_collapsed.contains(child.id);
      rows.add(
        _CategoryRow(
          category: child,
          depth: depth,
          hasChildren: grandchildren.isNotEmpty,
          expanded: expanded,
          onToggle: grandchildren.isEmpty
              ? null
              : () => setState(() {
                  if (expanded) {
                    _collapsed.add(child.id);
                  } else {
                    _collapsed.remove(child.id);
                  }
                }),
          productCount: counts[child.id] ?? 0,
          onEdit: () => _openDialog(category: child),
          onArchive: () => _archive(child),
          onRestore: () => _restore(child),
        ),
      );
      if (expanded) {
        rows.addAll(_buildTree(byParent, child.id, depth + 1, counts));
      }
    }
    return rows;
  }
}

class _CategoryRow extends StatelessWidget {
  final Category category;
  final int depth;
  final bool hasChildren;
  final bool expanded;
  final VoidCallback? onToggle;
  final int productCount;
  final VoidCallback onEdit;
  final VoidCallback onArchive;
  final VoidCallback onRestore;

  const _CategoryRow({
    required this.category,
    required this.depth,
    required this.hasChildren,
    required this.expanded,
    required this.onToggle,
    required this.productCount,
    required this.onEdit,
    required this.onArchive,
    required this.onRestore,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(left: depth * 28.0),
      child: Row(
        children: [
          if (hasChildren)
            IconButton(
              icon: Icon(
                expanded ? Icons.expand_more : Icons.chevron_right,
                semanticLabel: expanded ? 'Collapse' : 'Expand',
              ),
              tooltip: expanded ? 'Collapse' : 'Expand',
              onPressed: onToggle,
            )
          else
            const SizedBox(width: 48),
          Container(
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(AppRadii.md),
            ),
            child: Icon(
              categoryIcon(category.icon),
              size: 20,
              color: AppColors.accent,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(category.name, style: AppText.h3),
                if ((category.description ?? '').isNotEmpty)
                  Text(
                    category.description!,
                    style: AppText.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          StatusChip(
            label: productCount == 1 ? '1 product' : '$productCount products',
            color: productCount > 0
                ? AppColors.accent
                : AppColors.textSecondary,
          ),
          const SizedBox(width: AppSpacing.sm),
          StatusChip(
            label: category.isActive ? 'Active' : 'Archived',
            color: category.isActive ? AppColors.success : AppColors.warning,
          ),
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: 'Edit category',
            onPressed: onEdit,
          ),
          IconButton(
            icon: Icon(
              category.isActive
                  ? Icons.archive_outlined
                  : Icons.unarchive_outlined,
            ),
            tooltip: category.isActive
                ? 'Archive category'
                : 'Restore category',
            onPressed: category.isActive ? onArchive : onRestore,
          ),
        ],
      ),
    );
  }
}

/// Create/edit dialog. The parent dropdown excludes the edited category and
/// all of its descendants, so a circular hierarchy cannot be chosen; the
/// service still validates and any [CatalogException] is shown inline.
class _CategoryDialog extends StatefulWidget {
  final TaxonomyService service;
  final List<Category> allCategories;
  final Category? category;

  const _CategoryDialog({
    required this.service,
    required this.allCategories,
    this.category,
  });

  @override
  State<_CategoryDialog> createState() => _CategoryDialogState();
}

class _CategoryDialogState extends State<_CategoryDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _iconController;
  String? _parentId;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final category = widget.category;
    _nameController = TextEditingController(text: category?.name ?? '');
    _descriptionController = TextEditingController(
      text: category?.description ?? '',
    );
    _iconController = TextEditingController(text: category?.icon ?? '');
    _parentId = category?.parentId;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    _iconController.dispose();
    super.dispose();
  }

  Set<String> _excludedParentIds() {
    final category = widget.category;
    if (category == null) return {};
    final children = <String, List<String>>{};
    for (final c in widget.allCategories) {
      children.putIfAbsent(c.parentId ?? '', () => []).add(c.id);
    }
    final excluded = <String>{category.id};
    final queue = <String>[category.id];
    while (queue.isNotEmpty) {
      final current = queue.removeLast();
      for (final child in children[current] ?? const <String>[]) {
        if (excluded.add(child)) queue.add(child);
      }
    }
    return excluded;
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
      final icon = _iconController.text.trim();
      if (widget.category == null) {
        await widget.service.createCategory(
          name: name,
          parentId: _parentId,
          description: description.isEmpty ? null : description,
          icon: icon.isEmpty ? null : icon,
        );
      } else {
        await widget.service.updateCategory(
          id: widget.category!.id,
          name: name,
          parentId: _parentId,
          description: description.isEmpty ? null : description,
          icon: icon.isEmpty ? null : icon,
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
    final excluded = _excludedParentIds();
    final parentOptions = widget.allCategories
        .where((c) => !excluded.contains(c.id) && c.isActive)
        .toList();
    final isEditing = widget.category != null;
    return AlertDialog(
      title: Text(isEditing ? 'Edit category' : 'Add category'),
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
                  label: 'Name',
                  hint: 'e.g. Grocery',
                  autofocus: true,
                  validator: (value) {
                    final errors = validateCategory(
                      name: value ?? '',
                      parentId: _parentId,
                      categoryId: widget.category?.id ?? 'new',
                    );
                    return errors.isEmpty ? null : errors.first;
                  },
                ),
                const SizedBox(height: AppSpacing.lg),
                DropdownButtonFormField<String?>(
                  initialValue: _parentId,
                  decoration: const InputDecoration(
                    labelText: 'Parent category',
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('No parent (top-level)'),
                    ),
                    for (final c in parentOptions)
                      DropdownMenuItem<String?>(
                        value: c.id,
                        child: Text(c.name),
                      ),
                  ],
                  onChanged: (value) => setState(() => _parentId = value),
                ),
                const SizedBox(height: AppSpacing.lg),
                AppTextField(
                  controller: _descriptionController,
                  label: 'Description',
                  hint: 'What belongs in this category?',
                  maxLines: 2,
                ),
                const SizedBox(height: AppSpacing.lg),
                AppTextField(
                  controller: _iconController,
                  label: 'Icon name',
                  hint: 'e.g. shopping_basket',
                ),
                const SizedBox(height: AppSpacing.sm),
                const Text(
                  'Icon names are Material icon names such as '
                  'shopping_basket, local_drink, spa, home or store.',
                  style: AppText.caption,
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
          label: isEditing ? 'Save changes' : 'Create category',
          onPressed: _saving ? null : _save,
          isLoading: _saving,
        ),
      ],
    );
  }
}
