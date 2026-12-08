import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme/tokens.dart';
import '../../core/catalog/validation.dart';
import '../../core/database/app_database.dart';
import '../../shared/widgets/app_widgets.dart';
import '../catalog/catalog_service.dart';
import '../catalog/taxonomy_service.dart';

/// Parses a percent typed by the user ("18", "12.5") into integer basis
/// points (1800, 1250). Integer maths only — no `double` anywhere.
int? parsePercentToBps(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  final match = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(text);
  if (match == null) return null;
  final whole = int.parse(match.group(1)!);
  final frac = match.group(2);
  final fracBps = frac == null ? 0 : int.parse(frac.padRight(2, '0'));
  return whole * 100 + fracBps;
}

/// Formats integer basis points for display/editing: 1800 -> "18",
/// 1250 -> "12.5".
String formatBpsAsPercent(int bps) {
  final whole = bps ~/ 100;
  final frac = bps % 100;
  if (frac == 0) return '$whole';
  if (frac % 10 == 0) return '$whole.${frac ~/ 10}';
  return '$whole.${frac.toString().padLeft(2, '0')}';
}

/// Formats a date-only value (effective from/to). Tax dates are stored
/// as UTC midnight; format in UTC so the displayed day never shifts
/// with the device timezone.
String _formatDate(DateTime date) {
  final utc = date.toUtc();
  final y = utc.year.toString().padLeft(4, '0');
  final m = utc.month.toString().padLeft(2, '0');
  final d = utc.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

/// Normalizes a YYYY-MM-DD input to UTC midnight (date-only semantics).
DateTime _asUtcDate(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day);

/// HSN & tax profiles: two tabs. Rates are configurable data — the page
/// never claims GST legal compliance. All writes go through
/// [TaxonomyService].
class TaxPage extends StatelessWidget {
  const TaxPage({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('HSN & Tax Profiles'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Tax Profiles'),
              Tab(text: 'HSN Classifications'),
            ],
          ),
        ),
        body: const TabBarView(children: [_TaxProfilesTab(), _HsnTab()]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Tax profiles tab
// ---------------------------------------------------------------------------

class _TaxProfilesTab extends ConsumerStatefulWidget {
  const _TaxProfilesTab();

  @override
  ConsumerState<_TaxProfilesTab> createState() => _TaxProfilesTabState();
}

class _TaxProfilesTabState extends ConsumerState<_TaxProfilesTab> {
  final _searchController = TextEditingController();
  String _query = '';
  late Future<List<TaxProfile>> _future;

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

  Future<List<TaxProfile>> _load() =>
      ref.read(databaseProvider).getAllTaxProfiles();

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

  Future<void> _openDialog({TaxProfile? profile}) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) =>
          _TaxProfileDialog(service: _service, profile: profile),
    );
    if (saved == true) {
      _showOk(
        profile == null ? 'Tax profile created.' : 'Tax profile updated.',
      );
      _reload();
    }
  }

  Future<void> _archive(TaxProfile profile) async {
    try {
      await _service.archiveTaxProfile(profile.id);
      _showOk('Tax profile "${profile.name}" archived.');
      _reload();
    } on CatalogException catch (e) {
      _showError(e.message);
    }
  }

  Future<void> _restore(TaxProfile profile) async {
    try {
      await _service.restoreTaxProfile(profile.id);
      _showOk('Tax profile "${profile.name}" restored.');
      _reload();
    } on CatalogException catch (e) {
      _showError(e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.pagePaddingDesktop),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Verify rates with a qualified tax professional — rates '
                    'are configurable data, not legal advice.',
                    style: AppText.bodySmall,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Row(
                    children: [
                      const Text('Reference: ', style: AppText.bodySmall),
                      SelectableText(
                        'https://cbic-gst.gov.in/gst-invoice-rules.html',
                        style: AppText.bodySmall.copyWith(
                          color: AppColors.accent,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              Expanded(
                child: SearchField(
                  controller: _searchController,
                  hint: 'Search tax profiles…',
                  onChanged: (value) =>
                      setState(() => _query = value.trim().toLowerCase()),
                ),
              ),
              const SizedBox(width: AppSpacing.lg),
              AppButton(
                label: 'Add tax profile',
                icon: Icons.add,
                onPressed: () => _openDialog(),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Expanded(
            child: FutureBuilder<List<TaxProfile>>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const LoadingState(message: 'Loading tax profiles…');
                }
                if (snapshot.hasError) {
                  return ErrorState(
                    message: snapshot.error.toString(),
                    onRetry: _reload,
                  );
                }
                final visible = snapshot.data!.where((t) {
                  if (_query.isEmpty) return true;
                  return t.name.toLowerCase().contains(_query);
                }).toList();
                if (visible.isEmpty) {
                  return EmptyState(
                    icon: Icons.percent_outlined,
                    title: 'No tax profiles found',
                    message: _query.isEmpty
                        ? 'Add your first tax profile.'
                        : 'No tax profiles match "$_query".',
                    actionLabel: 'Add tax profile',
                    onAction: () => _openDialog(),
                  );
                }
                return Card(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SingleChildScrollView(
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('Name')),
                          DataColumn(label: Text('Rate'), numeric: true),
                          DataColumn(label: Text('CGST'), numeric: true),
                          DataColumn(label: Text('SGST'), numeric: true),
                          DataColumn(label: Text('IGST'), numeric: true),
                          DataColumn(label: Text('Inclusive')),
                          DataColumn(label: Text('Effective from')),
                          DataColumn(label: Text('Effective to')),
                          DataColumn(label: Text('Status')),
                          DataColumn(label: Text('Actions')),
                        ],
                        rows: [
                          for (final profile in visible)
                            DataRow(
                              cells: [
                                DataCell(Text(profile.name, style: AppText.h3)),
                                DataCell(
                                  Text(
                                    '${formatBpsAsPercent(profile.rateBps)}%',
                                  ),
                                ),
                                DataCell(
                                  Text(
                                    '${formatBpsAsPercent(profile.cgstBps)}%',
                                  ),
                                ),
                                DataCell(
                                  Text(
                                    '${formatBpsAsPercent(profile.sgstBps)}%',
                                  ),
                                ),
                                DataCell(
                                  Text(
                                    '${formatBpsAsPercent(profile.igstBps)}%',
                                  ),
                                ),
                                DataCell(
                                  Text(profile.isInclusive ? 'Yes' : 'No'),
                                ),
                                DataCell(
                                  Text(_formatDate(profile.effectiveFrom)),
                                ),
                                DataCell(
                                  Text(
                                    profile.effectiveTo == null
                                        ? '—'
                                        : _formatDate(profile.effectiveTo!),
                                  ),
                                ),
                                DataCell(
                                  StatusChip(
                                    label: profile.isActive
                                        ? 'Active'
                                        : 'Archived',
                                    color: profile.isActive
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
                                        tooltip: 'Edit tax profile',
                                        onPressed: () =>
                                            _openDialog(profile: profile),
                                      ),
                                      IconButton(
                                        icon: Icon(
                                          profile.isActive
                                              ? Icons.archive_outlined
                                              : Icons.unarchive_outlined,
                                        ),
                                        tooltip: profile.isActive
                                            ? 'Archive tax profile'
                                            : 'Restore tax profile',
                                        onPressed: profile.isActive
                                            ? () => _archive(profile)
                                            : () => _restore(profile),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Create/edit dialog for a tax profile. Rates are entered as percents and
/// converted to integer basis points; CGST + SGST must equal the rate and
/// IGST must equal the rate (validated by [validateTaxProfile]).
class _TaxProfileDialog extends StatefulWidget {
  final TaxonomyService service;
  final TaxProfile? profile;

  const _TaxProfileDialog({required this.service, this.profile});

  @override
  State<_TaxProfileDialog> createState() => _TaxProfileDialogState();
}

class _TaxProfileDialogState extends State<_TaxProfileDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _rateController;
  late final TextEditingController _cgstController;
  late final TextEditingController _sgstController;
  late final TextEditingController _igstController;
  late final TextEditingController _fromController;
  late final TextEditingController _toController;
  late bool _isInclusive;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final profile = widget.profile;
    _nameController = TextEditingController(text: profile?.name ?? '');
    _rateController = TextEditingController(
      text: profile == null ? '' : formatBpsAsPercent(profile.rateBps),
    );
    _cgstController = TextEditingController(
      text: profile == null ? '' : formatBpsAsPercent(profile.cgstBps),
    );
    _sgstController = TextEditingController(
      text: profile == null ? '' : formatBpsAsPercent(profile.sgstBps),
    );
    _igstController = TextEditingController(
      text: profile == null ? '' : formatBpsAsPercent(profile.igstBps),
    );
    _fromController = TextEditingController(
      text: profile == null
          ? _formatDate(DateTime.now().toUtc())
          : _formatDate(profile.effectiveFrom),
    );
    final effectiveTo = profile?.effectiveTo;
    _toController = TextEditingController(
      text: effectiveTo == null ? '' : _formatDate(effectiveTo),
    );
    _isInclusive = profile?.isInclusive ?? true;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _rateController.dispose();
    _cgstController.dispose();
    _sgstController.dispose();
    _igstController.dispose();
    _fromController.dispose();
    _toController.dispose();
    super.dispose();
  }

  String? _percentValidator(String? value, String label) {
    if (value == null || value.trim().isEmpty) {
      return '$label is required.';
    }
    if (parsePercentToBps(value) == null) {
      return '$label must be a percent like 18 or 12.5.';
    }
    return null;
  }

  List<String> _collectErrors() {
    final rateBps = parsePercentToBps(_rateController.text);
    final cgstBps = parsePercentToBps(_cgstController.text);
    final sgstBps = parsePercentToBps(_sgstController.text);
    final igstBps = parsePercentToBps(_igstController.text);
    if (rateBps == null ||
        cgstBps == null ||
        sgstBps == null ||
        igstBps == null) {
      return ['Enter valid percents for rate, CGST, SGST and IGST.'];
    }
    final parsedFrom = DateTime.tryParse(_fromController.text.trim());
    final parsedTo = _toController.text.trim().isEmpty
        ? null
        : DateTime.tryParse(_toController.text.trim());
    final from = parsedFrom == null ? null : _asUtcDate(parsedFrom);
    final to = parsedTo == null ? null : _asUtcDate(parsedTo);
    if (from == null) {
      return ['Effective from date must be YYYY-MM-DD.'];
    }
    if (_toController.text.trim().isNotEmpty && to == null) {
      return ['Effective to date must be YYYY-MM-DD or empty.'];
    }
    return validateTaxProfile(
      name: _nameController.text,
      rateBps: rateBps,
      cgstBps: cgstBps,
      sgstBps: sgstBps,
      igstBps: igstBps,
      effectiveFrom: from,
      effectiveTo: to,
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final errors = _collectErrors();
    if (errors.isNotEmpty) {
      setState(() => _error = errors.first);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final rateBps = parsePercentToBps(_rateController.text)!;
      final cgstBps = parsePercentToBps(_cgstController.text)!;
      final sgstBps = parsePercentToBps(_sgstController.text)!;
      final igstBps = parsePercentToBps(_igstController.text)!;
      final from = _asUtcDate(DateTime.parse(_fromController.text.trim()));
      final to = _toController.text.trim().isEmpty
          ? null
          : _asUtcDate(DateTime.parse(_toController.text.trim()));
      if (widget.profile == null) {
        await widget.service.createTaxProfile(
          name: _nameController.text.trim(),
          rateBps: rateBps,
          cgstBps: cgstBps,
          sgstBps: sgstBps,
          igstBps: igstBps,
          isInclusive: _isInclusive,
          effectiveFrom: from,
          effectiveTo: to,
        );
      } else {
        await widget.service.updateTaxProfile(
          id: widget.profile!.id,
          name: _nameController.text.trim(),
          rateBps: rateBps,
          cgstBps: cgstBps,
          sgstBps: sgstBps,
          igstBps: igstBps,
          isInclusive: _isInclusive,
          effectiveFrom: from,
          effectiveTo: to,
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
    final isEditing = widget.profile != null;
    return AlertDialog(
      title: Text(isEditing ? 'Edit tax profile' : 'Add tax profile'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppTextField(
                  controller: _nameController,
                  label: 'Profile name',
                  hint: 'e.g. GST 28%',
                  autofocus: true,
                  validator: (value) => (value ?? '').trim().isEmpty
                      ? 'Tax profile name cannot be empty.'
                      : null,
                ),
                const SizedBox(height: AppSpacing.lg),
                Row(
                  children: [
                    Expanded(
                      child: AppTextField(
                        controller: _rateController,
                        label: 'Rate (%)',
                        hint: '18',
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        validator: (value) => _percentValidator(value, 'Rate'),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: AppTextField(
                        controller: _cgstController,
                        label: 'CGST (%)',
                        hint: '9',
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        validator: (value) => _percentValidator(value, 'CGST'),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: AppTextField(
                        controller: _sgstController,
                        label: 'SGST (%)',
                        hint: '9',
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        validator: (value) => _percentValidator(value, 'SGST'),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: AppTextField(
                        controller: _igstController,
                        label: 'IGST (%)',
                        hint: '18',
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        validator: (value) => _percentValidator(value, 'IGST'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                const Text(
                  'CGST + SGST must equal the total rate; IGST must equal '
                  'the total rate.',
                  style: AppText.caption,
                ),
                const SizedBox(height: AppSpacing.lg),
                SwitchListTile(
                  title: const Text('Tax-inclusive pricing'),
                  subtitle: const Text(
                    'Prices include tax when on; tax is added on top when off.',
                  ),
                  value: _isInclusive,
                  onChanged: (value) => setState(() => _isInclusive = value),
                  contentPadding: EdgeInsets.zero,
                ),
                Row(
                  children: [
                    Expanded(
                      child: AppTextField(
                        controller: _fromController,
                        label: 'Effective from',
                        hint: '2026-04-01',
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: AppTextField(
                        controller: _toController,
                        label: 'Effective to (optional)',
                        hint: 'Leave empty if open-ended',
                      ),
                    ),
                  ],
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
          label: isEditing ? 'Save changes' : 'Create tax profile',
          onPressed: _saving ? null : _save,
          isLoading: _saving,
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// HSN classifications tab
// ---------------------------------------------------------------------------

class _HsnTab extends ConsumerStatefulWidget {
  const _HsnTab();

  @override
  ConsumerState<_HsnTab> createState() => _HsnTabState();
}

class _HsnTabState extends ConsumerState<_HsnTab> {
  final _searchController = TextEditingController();
  String _query = '';
  late Future<List<HsnClassification>> _future;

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

  Future<List<HsnClassification>> _load() =>
      ref.read(databaseProvider).getAllHsn();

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

  Future<void> _openDialog({HsnClassification? hsn}) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => _HsnDialog(service: _service, hsn: hsn),
    );
    if (saved == true) {
      _showOk(hsn == null ? 'HSN classification created.' : 'HSN updated.');
      _reload();
    }
  }

  Future<void> _archive(HsnClassification hsn) async {
    try {
      await _service.archiveHsn(hsn.id);
      _showOk('HSN ${hsn.code} archived.');
      _reload();
    } on CatalogException catch (e) {
      _showError(e.message);
    }
  }

  Future<void> _restore(HsnClassification hsn) async {
    try {
      await _service.restoreHsn(hsn.id);
      _showOk('HSN ${hsn.code} restored.');
      _reload();
    } on CatalogException catch (e) {
      _showError(e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.pagePaddingDesktop),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: SearchField(
                  controller: _searchController,
                  hint: 'Search HSN/SAC codes…',
                  onChanged: (value) =>
                      setState(() => _query = value.trim().toLowerCase()),
                ),
              ),
              const SizedBox(width: AppSpacing.lg),
              AppButton(
                label: 'Add HSN / SAC',
                icon: Icons.add,
                onPressed: () => _openDialog(),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Expanded(
            child: FutureBuilder<List<HsnClassification>>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const LoadingState(message: 'Loading HSN codes…');
                }
                if (snapshot.hasError) {
                  return ErrorState(
                    message: snapshot.error.toString(),
                    onRetry: _reload,
                  );
                }
                final visible = snapshot.data!.where((h) {
                  if (_query.isEmpty) return true;
                  return h.code.toLowerCase().contains(_query) ||
                      (h.description ?? '').toLowerCase().contains(_query);
                }).toList();
                if (visible.isEmpty) {
                  return EmptyState(
                    icon: Icons.numbers_outlined,
                    title: 'No HSN/SAC codes found',
                    message: _query.isEmpty
                        ? 'Add your first HSN or SAC classification.'
                        : 'No codes match "$_query".',
                    actionLabel: 'Add HSN / SAC',
                    onAction: () => _openDialog(),
                  );
                }
                return Card(
                  child: SingleChildScrollView(
                    child: DataTable(
                      columns: const [
                        DataColumn(label: Text('Code')),
                        DataColumn(label: Text('Type')),
                        DataColumn(label: Text('Description')),
                        DataColumn(label: Text('Notes')),
                        DataColumn(label: Text('Status')),
                        DataColumn(label: Text('Actions')),
                      ],
                      rows: [
                        for (final hsn in visible)
                          DataRow(
                            cells: [
                              DataCell(Text(hsn.code, style: AppText.h3)),
                              DataCell(Text(hsn.type)),
                              DataCell(
                                Text(
                                  hsn.description ?? '—',
                                  style: AppText.bodySmall,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              DataCell(
                                Text(
                                  hsn.notes ?? '—',
                                  style: AppText.bodySmall,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              DataCell(
                                StatusChip(
                                  label: hsn.isActive ? 'Active' : 'Archived',
                                  color: hsn.isActive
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
                                      tooltip: 'Edit HSN/SAC',
                                      onPressed: () => _openDialog(hsn: hsn),
                                    ),
                                    IconButton(
                                      icon: Icon(
                                        hsn.isActive
                                            ? Icons.archive_outlined
                                            : Icons.unarchive_outlined,
                                      ),
                                      tooltip: hsn.isActive
                                          ? 'Archive HSN/SAC'
                                          : 'Restore HSN/SAC',
                                      onPressed: hsn.isActive
                                          ? () => _archive(hsn)
                                          : () => _restore(hsn),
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
    );
  }
}

/// Create/edit dialog for an HSN/SAC classification. Codes are validated
/// with [validateHsnCode] (digits only, 4/6/8 digits by default).
class _HsnDialog extends StatefulWidget {
  final TaxonomyService service;
  final HsnClassification? hsn;

  const _HsnDialog({required this.service, this.hsn});

  @override
  State<_HsnDialog> createState() => _HsnDialogState();
}

class _HsnDialogState extends State<_HsnDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _codeController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _notesController;
  late String _type;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _codeController = TextEditingController(text: widget.hsn?.code ?? '');
    _descriptionController = TextEditingController(
      text: widget.hsn?.description ?? '',
    );
    _notesController = TextEditingController(text: widget.hsn?.notes ?? '');
    _type = widget.hsn?.type ?? 'HSN';
  }

  @override
  void dispose() {
    _codeController.dispose();
    _descriptionController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final code = _codeController.text.trim();
      final description = _descriptionController.text.trim();
      final notes = _notesController.text.trim();
      if (widget.hsn == null) {
        await widget.service.createHsn(
          code: code,
          description: description.isEmpty ? null : description,
          type: _type,
          notes: notes.isEmpty ? null : notes,
        );
      } else {
        await widget.service.updateHsn(
          id: widget.hsn!.id,
          code: code,
          description: description.isEmpty ? null : description,
          type: _type,
          notes: notes.isEmpty ? null : notes,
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
    final isEditing = widget.hsn != null;
    return AlertDialog(
      title: Text(isEditing ? 'Edit HSN/SAC' : 'Add HSN/SAC'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: AppTextField(
                        controller: _codeController,
                        label: 'Code',
                        hint: 'e.g. 1006',
                        autofocus: true,
                        keyboardType: TextInputType.number,
                        validator: (value) {
                          final errors = validateHsnCode(value ?? '');
                          return errors.isEmpty ? null : errors.first;
                        },
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _type,
                        decoration: const InputDecoration(labelText: 'Type'),
                        items: const [
                          DropdownMenuItem(value: 'HSN', child: Text('HSN')),
                          DropdownMenuItem(value: 'SAC', child: Text('SAC')),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            setState(() => _type = value);
                          }
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                AppTextField(
                  controller: _descriptionController,
                  label: 'Description',
                  hint: 'e.g. Rice',
                  maxLines: 2,
                ),
                const SizedBox(height: AppSpacing.lg),
                AppTextField(
                  controller: _notesController,
                  label: 'Notes',
                  hint: 'Optional notes',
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
          label: isEditing ? 'Save changes' : 'Create HSN/SAC',
          onPressed: _saving ? null : _save,
          isLoading: _saving,
        ),
      ],
    );
  }
}
