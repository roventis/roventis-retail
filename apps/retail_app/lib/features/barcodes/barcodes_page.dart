import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../app/providers.dart';
import '../../app/theme/tokens.dart';
import '../../core/barcode/barcode.dart';
import '../../core/database/app_database.dart';
import '../../core/money/money.dart';
import '../../core/scanner/scanner_service.dart';
import '../../shared/widgets/app_widgets.dart';
import '../catalog/barcode_service.dart';
import '../catalog/catalog_service.dart';
import 'scanner_field.dart';

final _timeFormat = DateFormat('dd MMM yyyy, HH:mm:ss');

/// Barcode registry + HID scanner test screen (Phase 2).
///
/// Top: scanner test panel ([ScannerCaptureField] + terminator/prefix/
/// suffix/max-length/duplicate-window config persisted via
/// [BarcodeScannerService.saveConfig]) and the last-scan result card.
/// Middle: scan history from the database. Bottom: the full barcode
/// registry with add / set-primary / deactivate / reassign actions.
///
/// Navigation note: the product detail route (`/products/<id>`) and the
/// product creation route (`/products/new?barcode=…`) do not exist in
/// `lib/app/router.dart` yet — they belong to the catalog screens. Until
/// they land, Open Details shows a details dialog (including the product
/// id) and Create Product shows a dialog with the barcode prefilled.
/// The Create Product path uses `context.go` whenever a GoRouter is in
/// scope, so it starts navigating as soon as the route exists.
class BarcodesPage extends ConsumerStatefulWidget {
  const BarcodesPage({super.key});

  @override
  ConsumerState<BarcodesPage> createState() => _BarcodesPageState();
}

class _BarcodesPageState extends ConsumerState<BarcodesPage> {
  // --- scanner config form ---
  ScannerTerminator _terminator = ScannerTerminator.enter;
  final _prefixCtrl = TextEditingController();
  final _suffixCtrl = TextEditingController();
  final _maxLengthCtrl = TextEditingController();
  final _dupWindowCtrl = TextEditingController();
  int _interKeyGapMs = 120;

  // --- last scan ---
  ScanResult? _lastScan;
  BarcodeLookup? _lastLookup;
  bool _lookupDone = false;

  // --- registry + history ---
  bool _loading = true;
  List<ProductBarcode> _barcodes = [];
  Map<String, Product> _productsById = {};
  Map<String, String> _categoryNames = {};
  Map<String, String> _variantNames = {};
  List<ScanEvent> _history = [];

  BarcodeScannerService get _scanner => ref.read(scannerServiceProvider);
  BarcodeService get _barcodesService => ref.read(barcodeServiceProvider);
  AppDatabase get _db => ref.read(databaseProvider);

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  @override
  void dispose() {
    _prefixCtrl.dispose();
    _suffixCtrl.dispose();
    _maxLengthCtrl.dispose();
    _dupWindowCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    await _scanner.loadConfig();
    final config = _scanner.config;
    _prefixCtrl.text = config.prefix;
    _suffixCtrl.text = config.suffix;
    _maxLengthCtrl.text = config.maxLength.toString();
    _dupWindowCtrl.text = config.duplicateWindowMs.toString();
    _terminator = config.terminator;
    _interKeyGapMs = config.interKeyGapMs;
    await _loadData();
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadData() async {
    final barcodes = await _db.getAllBarcodes();
    final products = await _db.getActiveProducts();
    final categories = await _db.getActiveCategories();
    final history = await _db.recentScanEvents();
    final variantNames = <String, String>{};
    final productIds = {
      for (final b in barcodes)
        if (b.variantId != null) b.productId,
    };
    for (final pid in productIds) {
      for (final v in await _db.variantsForProduct(pid)) {
        variantNames[v.id] = v.name;
      }
    }
    if (!mounted) return;
    setState(() {
      _barcodes = barcodes;
      _productsById = {for (final p in products) p.id: p};
      _categoryNames = {for (final c in categories) c.id: c.name};
      _variantNames = variantNames;
      _history = history;
    });
  }

  Future<void> _onScan(ScanResult result) async {
    final lookup = await _scanner.lookupLast();
    if (!mounted) return;
    setState(() {
      _lastScan = result;
      _lastLookup = lookup;
      _lookupDone = true;
    });
    await _loadData();
  }

  void _clearLastScan() {
    setState(() {
      _lastScan = null;
      _lastLookup = null;
      _lookupDone = false;
    });
  }

  Future<void> _saveConfig() async {
    final maxLength =
        int.tryParse(_maxLengthCtrl.text.trim()) ?? _scanner.config.maxLength;
    final dupWindow =
        int.tryParse(_dupWindowCtrl.text.trim()) ??
        _scanner.config.duplicateWindowMs;
    final next = ScannerConfig(
      terminator: _terminator,
      prefix: _prefixCtrl.text,
      suffix: _suffixCtrl.text,
      maxLength: maxLength.clamp(4, 48),
      interKeyGapMs: _interKeyGapMs,
      duplicateWindowMs: dupWindow.clamp(0, 60000),
    );
    await _scanner.saveConfig(next);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Scanner settings saved.')));
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _setPrimary(ProductBarcode row) async {
    try {
      await _barcodesService.setPrimary(row.id);
      await _loadData();
      _showSnack('Primary barcode updated.');
    } on CatalogException catch (e) {
      _showSnack(e.message);
    }
  }

  Future<void> _deactivate(ProductBarcode row) async {
    try {
      await _barcodesService.deactivateBarcode(row.id);
      await _loadData();
      _showSnack('Barcode ${row.barcode} deactivated.');
    } on CatalogException catch (e) {
      _showSnack(e.message);
    }
  }

  // --- dialogs ---

  void _showProductDetails(BarcodeLookup lookup) {
    final product = lookup.product;
    final category = _categoryNames[product.categoryId] ?? 'Uncategorised';
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(product.name),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _DetailRow('SKU', product.sku),
            _DetailRow(
              'Selling price',
              Money(product.sellingPricePaise).format(),
            ),
            _DetailRow('Category', category),
            _DetailRow('Brand', product.brand ?? '—'),
            if (lookup.variant != null)
              _DetailRow('Variant', lookup.variant!.name),
            _DetailRow('Barcode', lookup.barcode.barcode),
            _DetailRow('Product ID', product.id),
          ],
        ),
        actions: [
          if (GoRouter.maybeOf(context) != null)
            AppButton(
              label: 'Open details',
              onPressed: () {
                Navigator.pop(context);
                context.push('/products/${product.id}');
              },
            ),
          AppButton(label: 'Close', onPressed: () => Navigator.pop(context)),
        ],
      ),
    );
  }

  void _createProduct(String barcode) {
    // The catalog product form owns this route; push it when a GoRouter
    // is in scope (real app) so the form can pop back to this page.
    // In tests there is no router, so fall back to a dialog with the
    // barcode prefilled.
    if (GoRouter.maybeOf(context) != null) {
      context.push('/products/new?barcode=${Uri.encodeComponent(barcode)}');
      return;
    }
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Create product'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'This barcode is not registered. Create a product with '
              'this barcode prefilled:',
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: TextEditingController(text: barcode),
              readOnly: true,
              decoration: const InputDecoration(labelText: 'Barcode'),
            ),
            const SizedBox(height: AppSpacing.sm),
            const Text(
              'The product form opens with this barcode prefilled in '
              'the real app.',
              style: AppText.bodySmall,
            ),
          ],
        ),
        actions: [
          AppButton(label: 'Close', onPressed: () => Navigator.pop(context)),
        ],
      ),
    );
  }

  Future<void> _showAddBarcode() async {
    final products = _productsById.values.toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    if (products.isEmpty) {
      _showSnack('No active products yet — create a product first.');
      return;
    }
    String selectedProductId = products.first.id;
    var isPrimary = false;
    var format = BarcodeFormat.unknown;
    String? error;
    final barcodeCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final added = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Add barcode'),
          content: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                InputDecorator(
                  decoration: const InputDecoration(labelText: 'Product'),
                  child: DropdownButton<String>(
                    value: selectedProductId,
                    isExpanded: true,
                    underline: const SizedBox(),
                    items: [
                      for (final p in products)
                        DropdownMenuItem(value: p.id, child: Text(p.name)),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        setDialogState(() => selectedProductId = v);
                      }
                    },
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  controller: barcodeCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Barcode',
                    hintText: 'Scan or type the barcode',
                  ),
                  validator: (v) => validateBarcode(v ?? ''),
                  onChanged: (v) =>
                      setDialogState(() => format = detectBarcodeFormat(v)),
                ),
                const SizedBox(height: AppSpacing.sm),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Format: ${format.label}',
                    style: AppText.bodySmall.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                CheckboxListTile(
                  title: const Text('Set as primary barcode'),
                  value: isPrimary,
                  contentPadding: EdgeInsets.zero,
                  onChanged: (v) =>
                      setDialogState(() => isPrimary = v ?? false),
                ),
                if (error != null)
                  Text(
                    error!,
                    style: AppText.bodySmall.copyWith(color: AppColors.danger),
                  ),
              ],
            ),
          ),
          actions: [
            AppButton(
              label: 'Cancel',
              kind: AppButtonKind.secondary,
              onPressed: () => Navigator.pop(context, false),
            ),
            AppButton(
              label: 'Add barcode',
              onPressed: () async {
                if (!(formKey.currentState?.validate() ?? false)) return;
                try {
                  await _barcodesService.addBarcode(
                    productId: selectedProductId,
                    value: barcodeCtrl.text,
                    isPrimary: isPrimary,
                  );
                  if (context.mounted) Navigator.pop(context, true);
                } on CatalogException catch (e) {
                  setDialogState(() => error = e.message);
                }
              },
            ),
          ],
        ),
      ),
    );
    if (added == true) {
      await _loadData();
      _showSnack('Barcode added.');
    }
  }

  Future<void> _showReassign(ProductBarcode row) async {
    final products = _productsById.values.toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    String selectedProductId = products.first.id;
    final confirmCtrl = TextEditingController();
    final reassigned = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Reassign barcode'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Move ${row.barcode} to another product. The current '
                'owner keeps an audit trail entry. Archived products '
                'never release their barcodes automatically.',
              ),
              const SizedBox(height: AppSpacing.md),
              InputDecorator(
                decoration: const InputDecoration(labelText: 'New product'),
                child: DropdownButton<String>(
                  value: selectedProductId,
                  isExpanded: true,
                  underline: const SizedBox(),
                  items: [
                    for (final p in products)
                      DropdownMenuItem(value: p.id, child: Text(p.name)),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      setDialogState(() => selectedProductId = v);
                    }
                  },
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: confirmCtrl,
                decoration: const InputDecoration(
                  labelText: 'Type CONFIRM to reassign',
                  hintText: 'CONFIRM',
                ),
                onChanged: (_) => setDialogState(() {}),
              ),
            ],
          ),
          actions: [
            AppButton(
              label: 'Cancel',
              kind: AppButtonKind.secondary,
              onPressed: () => Navigator.pop(context, false),
            ),
            AppButton(
              label: 'Reassign',
              kind: AppButtonKind.danger,
              onPressed: confirmCtrl.text.trim() == 'CONFIRM'
                  ? () async {
                      try {
                        await _barcodesService.reassignBarcode(
                          barcodeId: row.id,
                          newProductId: selectedProductId,
                        );
                        if (context.mounted) Navigator.pop(context, true);
                      } on CatalogException catch (e) {
                        if (context.mounted) {
                          Navigator.pop(context, false);
                          _showSnack(e.message);
                        }
                      }
                    }
                  : null,
            ),
          ],
        ),
      ),
    );
    if (reassigned == true) {
      await _loadData();
      _showSnack('Barcode reassigned.');
    }
  }

  // --- build ---

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: LoadingState(message: 'Loading barcodes…'));
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Barcodes')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.pagePaddingDesktop),
        child: Column(
          // Stretch so every section card is full-width even when its
          // content is short (e.g. an empty scan history).
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Barcode registry & scanner', style: AppText.h1),
            const SizedBox(height: AppSpacing.sm),
            const Text(
              'Test the HID wedge scanner, look barcodes up in the '
              'catalog, and manage the barcode registry.',
              style: AppText.bodySmall,
            ),
            const SizedBox(height: AppSpacing.sectionGap),
            _scannerPanel(),
            const SizedBox(height: AppSpacing.sectionGap),
            if (_lastScan != null) ...[
              _lastScanCard(),
              const SizedBox(height: AppSpacing.sectionGap),
            ],
            _historyCard(),
            const SizedBox(height: AppSpacing.sectionGap),
            _registryCard(),
          ],
        ),
      ),
    );
  }

  Widget _scannerPanel() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Scanner test', style: AppText.h2),
            const SizedBox(height: AppSpacing.xs),
            const Text(
              'USB and Bluetooth HID scanners behave as keyboards: they '
              'type the barcode and send a terminator key. Capture only '
              'happens while the scanner field below is focused.',
              style: AppText.bodySmall,
            ),
            const SizedBox(height: AppSpacing.md),
            ScannerCaptureField(onScan: _onScan, onClear: _clearLastScan),
            const Divider(height: AppSpacing.xxl),
            const Text('Scanner settings', style: AppText.h3),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.lg,
              runSpacing: AppSpacing.md,
              children: [
                SizedBox(
                  width: 180,
                  child: InputDecorator(
                    decoration: const InputDecoration(labelText: 'Terminator'),
                    child: DropdownButton<ScannerTerminator>(
                      value: _terminator,
                      isExpanded: true,
                      underline: const SizedBox(),
                      items: const [
                        DropdownMenuItem(
                          value: ScannerTerminator.enter,
                          child: Text('Enter'),
                        ),
                        DropdownMenuItem(
                          value: ScannerTerminator.tab,
                          child: Text('Tab'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _terminator = v);
                      },
                    ),
                  ),
                ),
                SizedBox(
                  width: 140,
                  child: TextField(
                    controller: _prefixCtrl,
                    decoration: const InputDecoration(labelText: 'Prefix'),
                  ),
                ),
                SizedBox(
                  width: 140,
                  child: TextField(
                    controller: _suffixCtrl,
                    decoration: const InputDecoration(labelText: 'Suffix'),
                  ),
                ),
                SizedBox(
                  width: 140,
                  child: TextField(
                    controller: _maxLengthCtrl,
                    decoration: const InputDecoration(labelText: 'Max length'),
                    keyboardType: TextInputType.number,
                  ),
                ),
                SizedBox(
                  width: 180,
                  child: TextField(
                    controller: _dupWindowCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Duplicate window (ms)',
                    ),
                    keyboardType: TextInputType.number,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            AppButton(label: 'Save scanner settings', onPressed: _saveConfig),
          ],
        ),
      ),
    );
  }

  Widget _lastScanCard() {
    final scan = _lastScan!;
    final lookup = _lastLookup;
    final found = _lookupDone && lookup != null;
    final format = detectBarcodeFormat(scan.raw);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text('Last scan', style: AppText.h2),
                const SizedBox(width: AppSpacing.sm),
                StatusChip(
                  label: found ? 'Found' : 'Not registered',
                  color: found ? AppColors.success : AppColors.warning,
                ),
                if (scan.isDuplicate) ...[
                  const SizedBox(width: AppSpacing.sm),
                  const StatusChip(
                    label: 'Duplicate scan',
                    color: AppColors.warning,
                  ),
                ],
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.clear),
                  tooltip: 'Clear last scan',
                  onPressed: _clearLastScan,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            _DetailRow('Scanned value', scan.raw),
            _DetailRow('Normalized', scan.normalized),
            _DetailRow('Format', format.label),
            _DetailRow('Scanned at', _timeFormat.format(scan.at)),
            _DetailRow(
              'Input',
              scan.fromScanner ? 'Scanner (fast wedge input)' : 'Manual entry',
            ),
            if (scan.isDuplicate)
              const Padding(
                padding: EdgeInsets.only(top: AppSpacing.sm),
                child: Text(
                  'Duplicate scan — this barcode was scanned again '
                  'inside the duplicate window.',
                  style: AppText.bodySmall,
                ),
              ),
            if (lookup != null) ...[
              const Divider(height: AppSpacing.xxl),
              Text(lookup.product.name, style: AppText.h3),
              const SizedBox(height: AppSpacing.sm),
              _DetailRow('SKU', lookup.product.sku),
              _DetailRow(
                'Selling price',
                Money(lookup.product.sellingPricePaise).format(),
              ),
              _DetailRow(
                'Category',
                _categoryNames[lookup.product.categoryId] ?? 'Uncategorised',
              ),
              _DetailRow('Brand', lookup.product.brand ?? '—'),
              if (lookup.variant != null)
                _DetailRow('Variant', lookup.variant!.name),
              const SizedBox(height: AppSpacing.md),
              AppButton(
                label: 'Open Details',
                onPressed: () => _showProductDetails(lookup),
              ),
            ] else if (_lookupDone) ...[
              const Divider(height: AppSpacing.xxl),
              const Text(
                'This barcode is not registered in the catalog.',
                style: AppText.body,
              ),
              const SizedBox(height: AppSpacing.md),
              AppButton(
                label: 'Create Product',
                onPressed: () => _createProduct(scan.normalized),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _historyCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Scan history', style: AppText.h2),
            const SizedBox(height: AppSpacing.md),
            if (_history.isEmpty)
              const Text('No scans recorded yet.', style: AppText.bodySmall)
            else
              for (final event in _history)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          event.barcodeNormalized,
                          style: AppText.body,
                        ),
                      ),
                      StatusChip(
                        label: event.result == 'found' ? 'Found' : 'Unknown',
                        color: event.result == 'found'
                            ? AppColors.success
                            : AppColors.warning,
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Text(
                        _timeFormat.format(event.createdAt),
                        style: AppText.bodySmall.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Widget _registryCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text('Barcode registry', style: AppText.h2),
                const SizedBox(width: AppSpacing.sm),
                StatusChip(
                  label: '${_barcodes.length} barcodes',
                  color: AppColors.accent,
                ),
                const Spacer(),
                AppButton(
                  label: 'Add barcode',
                  icon: Icons.add,
                  onPressed: _showAddBarcode,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            if (_barcodes.isEmpty)
              const EmptyState(
                icon: Icons.qr_code_2_outlined,
                title: 'No barcodes registered',
                message: 'Add a barcode to start building the registry.',
              )
            else
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: 1040,
                  child: Column(
                    children: [
                      _registryHeaderRow(),
                      const Divider(height: 1),
                      for (final row in _barcodes) _registryRow(row: row),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _registryHeaderRow() {
    const style = AppText.caption;
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        children: [
          Expanded(flex: 2, child: Text('BARCODE', style: style)),
          Expanded(flex: 2, child: Text('NORMALIZED', style: style)),
          Expanded(flex: 1, child: Text('FORMAT', style: style)),
          Expanded(flex: 2, child: Text('PRODUCT', style: style)),
          Expanded(flex: 1, child: Text('VARIANT', style: style)),
          Expanded(flex: 1, child: Text('PRIMARY', style: style)),
          Expanded(flex: 1, child: Text('STATUS', style: style)),
          Expanded(flex: 2, child: Text('ACTIONS', style: style)),
        ],
      ),
    );
  }

  Widget _registryRow({required ProductBarcode row}) {
    final product = _productsById[row.productId];
    final format = BarcodeFormat.values.firstWhere(
      (f) => f.name == row.format,
      orElse: () => BarcodeFormat.unknown,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        children: [
          Expanded(flex: 2, child: Text(row.barcode, style: AppText.bodySmall)),
          Expanded(
            flex: 2,
            child: Text(row.normalized, style: AppText.bodySmall),
          ),
          Expanded(
            flex: 1,
            child: Text(format.label, style: AppText.bodySmall),
          ),
          Expanded(
            flex: 2,
            child: Text(
              product?.name ?? 'Unknown product',
              style: AppText.bodySmall,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            flex: 1,
            child: Text(
              row.variantId == null ? '—' : _variantNames[row.variantId] ?? '—',
              style: AppText.bodySmall,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            flex: 1,
            child: Icon(
              row.isPrimary ? Icons.star : Icons.star_border,
              size: 18,
              color: row.isPrimary
                  ? AppColors.warning
                  : AppColors.textSecondary,
            ),
          ),
          Expanded(
            flex: 1,
            child: StatusChip(
              label: row.isActive ? 'Active' : 'Deactivated',
              color: row.isActive ? AppColors.success : AppColors.textSecondary,
            ),
          ),
          Expanded(
            flex: 2,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.star, size: 18),
                  tooltip: 'Set primary',
                  onPressed: row.isPrimary || !row.isActive
                      ? null
                      : () => _setPrimary(row),
                ),
                IconButton(
                  icon: const Icon(Icons.block, size: 18),
                  tooltip: 'Deactivate',
                  onPressed: row.isActive ? () => _deactivate(row) : null,
                ),
                IconButton(
                  icon: const Icon(Icons.swap_horiz, size: 18),
                  tooltip: 'Reassign',
                  onPressed: () => _showReassign(row),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;

  const _DetailRow(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: AppText.bodySmall.copyWith(color: AppColors.textSecondary),
            ),
          ),
          Expanded(child: SelectableText(value, style: AppText.body)),
        ],
      ),
    );
  }
}
