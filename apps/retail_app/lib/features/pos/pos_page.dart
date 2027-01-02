import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme/tokens.dart';
import '../../core/checkout/discount_calculation.dart';
import '../../core/checkout/gst_calculation.dart';
import '../../core/checkout/invoice_number.dart';
import '../../core/database/app_database.dart';
import '../../core/money/money.dart';
import '../../shared/widgets/app_widgets.dart';
import '../checkout/checkout_service.dart';
import 'cart.dart';
import 'discount_dialog.dart';
import 'payment_dialog.dart';
import 'sale_completion_page.dart';

/// Cashier screen — Phase 3: fully functional checkout.
///
/// The cart lives in [posCartProvider]: lines, discounts, supply type
/// and totals are computed in the notifier with the integer-paise
/// GST/discount engine, never in widget builds. Charging opens the
/// payment dialog; only [CheckoutService.completeCheckout] returning a
/// persisted sale opens the completion screen.
class PosPage extends ConsumerStatefulWidget {
  const PosPage({super.key});

  @override
  ConsumerState<PosPage> createState() => _PosPageState();
}

class _PosPageState extends ConsumerState<PosPage> {
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  final _customerNameController = TextEditingController();
  final _customerStateController = TextEditingController();
  String _query = '';
  String? _categoryFilter;

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    _customerNameController.dispose();
    _customerStateController.dispose();
    super.dispose();
  }

  void _showError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _addProduct(Product product) async {
    if (product.productType == 'variable') {
      final variant = await _pickVariant(product);
      if (variant == null) return;
      final error = await ref
          .read(posCartProvider.notifier)
          .addProduct(product, variant: variant);
      if (error != null && mounted) _showError(error);
      return;
    }
    final error = await ref.read(posCartProvider.notifier).addProduct(product);
    if (error != null && mounted) _showError(error);
  }

  /// Variant picker: variant barcodes already resolve to the variant via
  /// the scanner path; grid taps on a variable product ask here.
  Future<ProductVariant?> _pickVariant(Product product) async {
    final db = ref.read(databaseProvider);
    final variants = await db.variantsForProduct(product.id);
    final active = variants.where((v) => v.isActive).toList();
    if (active.isEmpty || !mounted) return null;
    return showDialog<ProductVariant>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Choose a variant — ${product.name}'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final v in active)
                ListTile(
                  title: Text(v.name),
                  subtitle: Text(v.sku),
                  trailing: Text(Money(v.sellingPricePaise).format()),
                  onTap: () => Navigator.of(context).pop(v),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  Future<void> _openPayment() async {
    final cart = ref.read(posCartProvider);
    if (cart.isEmpty || cart.bill == null) return;
    if (cart.supply == SupplyType.inter &&
        !isValidStateCode(cart.customerStateCode)) {
      _showError(
        'An inter-state (IGST) sale needs the customer state code '
        '(2 digits, e.g. 29 for Karnataka).',
      );
      return;
    }
    final db = ref.read(databaseProvider);
    final upiId = await db.getSetting('upi_id');
    final store = await db.getStore();
    if (!mounted) return;
    final completed = await showDialog<CompletedSale>(
      context: context,
      barrierDismissible: true,
      builder: (context) => PaymentDialog(
        bill: cart.bill!,
        upiId: upiId,
        storeName: store?.name,
        onSubmit: (payments) async {
          final service = CheckoutService(ref.read(databaseProvider));
          return service.completeCheckout(
            ref.read(posCartProvider).toRequest(payments: payments),
          );
        },
      ),
    );
    if (completed == null || !mounted) return;
    // A successful checkout changes everything the dashboard aggregates
    // (sales totals, bill/item counts, GST, payment-method totals,
    // inventory value, low stock, recent sales) and the sales history.
    // Both providers are cached FutureProviders whose only watched
    // dependency is the (unchanging) database instance, so without an
    // explicit invalidation they keep showing pre-sale values until the
    // app restarts (DEFECT-1). Invalidate here, as soon as success is
    // known and before the completion page opens, so any later visit to
    // the dashboard or sales history re-queries the persisted records.
    // A failed checkout never reaches this point (the payment dialog
    // stays open), so no fictitious sale can appear; an idempotent
    // repeat returns the original persisted sale, so re-querying can
    // never double-count. Metrics are never fabricated — they are
    // recomputed from the database by the providers themselves.
    ref.invalidate(dashboardMetricsProvider);
    ref.invalidate(salesHistoryProvider);
    if (!mounted) return;
    // The completion screen returns true for "New sale": only then is
    // the cart cleared (with a fresh idempotency key) and the product
    // grid + stock refreshed.
    final startNew = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => SaleCompletionPage(completed: completed, store: store),
      ),
    );
    if (startNew == true && mounted) {
      ref.read(posCartProvider.notifier).clear();
      _customerNameController.clear();
      _customerStateController.clear();
      setState(() {});
    }
  }

  Future<void> _editLineDiscount(PosCartLine line) async {
    final discount = await showDialog<Discount>(
      context: context,
      builder: (_) => DiscountEditorDialog(
        title: 'Discount — ${line.name}',
        current: line.itemDiscount,
        maxFixedPaise: line.unitPrice.paise * line.quantity,
      ),
    );
    if (discount == null) return;
    final error = ref
        .read(posCartProvider.notifier)
        .setItemDiscount(line.productId, line.variantId, discount);
    if (error != null && mounted) _showError(error);
  }

  Future<void> _editBillDiscount(PosCart cart) async {
    final discount = await showDialog<Discount>(
      context: context,
      builder: (_) => DiscountEditorDialog(
        title: 'Bill discount',
        current: cart.billDiscount,
        maxFixedPaise: cart.bill?.subtotalPaise ?? 0,
      ),
    );
    if (discount == null) return;
    final error = ref.read(posCartProvider.notifier).setBillDiscount(discount);
    if (error != null && mounted) _showError(error);
  }

  String _discountLabel(Discount discount) {
    return switch (discount.type) {
      DiscountType.none => 'Discount',
      DiscountType.fixedPaise => '−${Money(discount.value).format()}',
      // Percent in basis points, formatted with integer math only:
      // 1000 -> 10%, 1250 -> 12.5%, 1225 -> 12.25%.
      DiscountType.percentBps => () {
        final whole = discount.value ~/ 100;
        final frac = discount.value % 100;
        if (frac == 0) return '−$whole%';
        if (frac % 10 == 0) return '−$whole.${frac ~/ 10}%';
        return '−$whole.${frac.toString().padLeft(2, '0')}%';
      }(),
    };
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(databaseProvider);
    final cart = ref.watch(posCartProvider);
    final isWide = MediaQuery.of(context).size.width >= AppBreakpoints.tablet;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.f2): () =>
            _searchFocus.requestFocus(),
        const SingleActivator(LogicalKeyboardKey.f4): _openPayment,
        const SingleActivator(LogicalKeyboardKey.enter, control: true):
            _openPayment,
        const SingleActivator(LogicalKeyboardKey.escape): () {
          _searchController.clear();
          setState(() => _query = '');
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Point of Sale'),
            actions: const [
              Padding(
                padding: EdgeInsets.only(right: AppSpacing.lg),
                child: StatusChip(
                  label: 'CHECKOUT LIVE',
                  color: AppColors.success,
                ),
              ),
            ],
          ),
          body: isWide
              ? _buildDesktop(context, db, cart)
              : _buildMobile(context, db, cart),
        ),
      ),
    );
  }

  Widget _buildDesktop(BuildContext context, AppDatabase db, PosCart cart) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: _productPane(context, db)),
        Container(
          width: 380,
          height: double.infinity,
          decoration: const BoxDecoration(
            border: Border(left: BorderSide(color: AppColors.border)),
          ),
          child: _cartPane(context, cart),
        ),
      ],
    );
  }

  Widget _buildMobile(BuildContext context, AppDatabase db, PosCart cart) {
    // No Expanded widgets inside the scroll view: the cart pane renders
    // in compact (fixed-height) mode on mobile.
    return SingleChildScrollView(
      child: Column(
        children: [
          SizedBox(height: 420, child: _productPane(context, db)),
          _cartPane(context, cart, expand: false),
        ],
      ),
    );
  }

  Widget _productPane(BuildContext context, AppDatabase db) {
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SearchField(
            controller: _searchController,
            focusNode: _searchFocus,
            hint: 'Scan barcode or search products…  (F2)',
            onChanged: (v) => setState(() => _query = v),
            onBarcodeSubmitted: () async {
              final code = _searchController.text.trim();
              if (code.isEmpty) return;
              final error = await ref
                  .read(posCartProvider.notifier)
                  .addByBarcode(code);
              if (!mounted) return;
              if (error != null) {
                _showError(error);
                return;
              }
              _searchController.clear();
              setState(() => _query = '');
            },
          ),
          const SizedBox(height: AppSpacing.md),
          FutureBuilder<List<Category>>(
            future: db.getActiveCategories(),
            builder: (context, snap) {
              if (!snap.hasData) return const SizedBox.shrink();
              return Wrap(
                spacing: AppSpacing.sm,
                children: [
                  FilterChip(
                    label: const Text('All'),
                    selected: _categoryFilter == null,
                    onSelected: (_) => setState(() => _categoryFilter = null),
                  ),
                  for (final c in snap.data!)
                    FilterChip(
                      label: Text(c.name),
                      selected: _categoryFilter == c.id,
                      onSelected: (_) => setState(() => _categoryFilter = c.id),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: AppSpacing.md),
          Expanded(
            child: FutureBuilder<List<Product>>(
              future: _query.isEmpty
                  ? db.getActiveProducts()
                  : db.searchProducts(_query),
              builder: (context, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const LoadingState(message: 'Loading products…');
                }
                if (snap.hasError) {
                  return ErrorState(message: '${snap.error}');
                }
                var products = snap.data ?? const <Product>[];
                if (_categoryFilter != null) {
                  products = products
                      .where((p) => p.categoryId == _categoryFilter)
                      .toList();
                }
                if (products.isEmpty) {
                  return const EmptyState(
                    icon: Icons.search_off_outlined,
                    title: 'No products found',
                    message:
                        'Try a different search, or add products under Products.',
                  );
                }
                return FutureBuilder<Map<String, int>>(
                  future: db.stockByProduct(),
                  builder: (context, stockSnap) {
                    final stock = stockSnap.data ?? const {};
                    return GridView.builder(
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 220,
                            mainAxisSpacing: AppSpacing.md,
                            crossAxisSpacing: AppSpacing.md,
                            // Tall enough for the card content even on the
                            // first frame (fallback font metrics) — the Card
                            // margin (4) + Padding (12) consume 32px.
                            mainAxisExtent: 176,
                          ),
                      itemCount: products.length,
                      itemBuilder: (context, i) {
                        final p = products[i];
                        final qty = (stock[p.id] ?? 0) ~/ 1000;
                        return _ProductCard(
                          product: p,
                          stockQty: qty,
                          onTap: () => _addProduct(p),
                        );
                      },
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _cartPane(BuildContext context, PosCart cart, {bool expand = true}) {
    final bill = cart.bill;
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Text('Current bill', style: AppText.h2),
              const Spacer(),
              TextButton.icon(
                onPressed: cart.isEmpty
                    ? null
                    : () {
                        ref.read(posCartProvider.notifier).clear();
                        _customerNameController.clear();
                        _customerStateController.clear();
                      },
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('Clear'),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          if (cart.isEmpty)
            expand
                ? const Expanded(
                    child: EmptyState(
                      icon: Icons.shopping_cart_outlined,
                      title: 'Cart is empty',
                      message: 'Scan a barcode or tap a product to add it.',
                    ),
                  )
                : const Padding(
                    padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
                    child: EmptyState(
                      icon: Icons.shopping_cart_outlined,
                      title: 'Cart is empty',
                      message: 'Scan a barcode or tap a product to add it.',
                    ),
                  )
          else if (expand)
            Expanded(child: _cartList(cart))
          else
            SizedBox(height: 260, child: _cartList(cart)),
          if (cart.hasVariantLines)
            const Padding(
              padding: EdgeInsets.only(top: AppSpacing.sm),
              child: Text(
                'Variant items draw from the parent product’s stock.',
                style: AppText.caption,
              ),
            ),
          const Divider(),
          if (bill != null) ...[
            _totalRow('Subtotal', Money(bill.subtotalPaise).format()),
            if (bill.itemDiscountPaise > 0)
              _totalRow(
                'Item discount',
                '−${Money(bill.itemDiscountPaise).format()}',
              ),
            _discountRow(cart),
            _totalRow('Taxable value', Money(bill.taxablePaise).format()),
            if (bill.cgstPaise > 0)
              _totalRow('CGST', Money(bill.cgstPaise).format()),
            if (bill.sgstPaise > 0)
              _totalRow('SGST', Money(bill.sgstPaise).format()),
            if (bill.igstPaise > 0)
              _totalRow('IGST', Money(bill.igstPaise).format()),
            _totalRow(
              'Total GST',
              Money(bill.totalTaxPaise).format(),
              isSecondary: true,
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('TOTAL', style: AppText.h2),
                Text(
                  Money(bill.grandTotalPaise).format(),
                  style: AppText.moneyLarge,
                ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          _supplySection(cart),
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            label: 'Charge  •  F4',
            icon: Icons.payments_outlined,
            onPressed: cart.isEmpty ? null : _openPayment,
          ),
          const SizedBox(height: AppSpacing.sm),
          const Text(
            'Shortcuts: F2 search • F4 payment • Ctrl+Enter charge • Esc clear search',
            style: AppText.caption,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _discountRow(PosCart cart) {
    final discount = cart.billDiscount;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          TextButton(
            onPressed: () => _editBillDiscount(cart),
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              discount.isNone
                  ? 'Bill discount'
                  : 'Bill discount (${_discountLabel(discount)})',
              style: AppText.body.copyWith(color: AppColors.accent),
            ),
          ),
          Text(
            discount.isNone
                ? '—'
                : '−${Money(cart.bill?.billDiscountPaise ?? 0).format()}',
            style: AppText.body,
          ),
        ],
      ),
    );
  }

  Widget _supplySection(PosCart cart) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<SupplyType>(
          segments: const [
            ButtonSegment(
              value: SupplyType.intra,
              label: Text('Intra-state'),
              icon: Icon(Icons.home_outlined, size: 18),
            ),
            ButtonSegment(
              value: SupplyType.inter,
              label: Text('Inter-state'),
              icon: Icon(Icons.public_outlined, size: 18),
            ),
          ],
          selected: {cart.supply},
          onSelectionChanged: (selected) =>
              ref.read(posCartProvider.notifier).setSupply(selected.first),
        ),
        const SizedBox(height: AppSpacing.sm),
        TextField(
          controller: _customerNameController,
          decoration: const InputDecoration(
            labelText: 'Customer name (optional)',
          ),
          onChanged: (v) =>
              ref.read(posCartProvider.notifier).setCustomerName(v),
        ),
        if (cart.supply == SupplyType.inter) ...[
          const SizedBox(height: AppSpacing.sm),
          TextField(
            key: const Key('customer-state-code'),
            controller: _customerStateController,
            maxLength: 2,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Customer state code',
              hintText: 'e.g. 29 for Karnataka',
              counterText: '',
              errorText:
                  cart.isEmpty || isValidStateCode(cart.customerStateCode)
                  ? null
                  : 'Enter a 2-digit state code (01–38).',
            ),
            onChanged: (v) =>
                ref.read(posCartProvider.notifier).setCustomerStateCode(v),
          ),
        ],
      ],
    );
  }

  Widget _cartList(PosCart cart) {
    return ListView.separated(
      itemCount: cart.lines.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final line = cart.lines[i];
        final billLine = cart.bill?.lines[i];
        // Two rows: name + line total on top, price × qty + controls
        // below. A ListTile put the name beside a ~280px trailing
        // control row, squeezing "Tata Salt 1 kg" into a 4-line wrap.
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      line.name,
                      style: AppText.body,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    Money(
                      billLine?.lineTotalPaise ??
                          line.unitPrice.paise * line.quantity,
                    ).format(),
                    style: AppText.body.copyWith(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${line.unitPrice.format()} × ${line.quantity}'
                      '${line.itemDiscount.isNone ? '' : '  ·  ${_discountLabel(line.itemDiscount)}'}',
                      style: AppText.bodySmall,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.remove),
                    tooltip: 'Decrease quantity',
                    onPressed: () async {
                      final error = await ref
                          .read(posCartProvider.notifier)
                          .setQuantity(
                            line.productId,
                            line.variantId,
                            line.quantity - 1,
                          );
                      if (error != null && context.mounted) _showError(error);
                    },
                  ),
                  Text('${line.quantity}', style: AppText.body),
                  IconButton(
                    icon: const Icon(Icons.add),
                    tooltip: 'Increase quantity',
                    onPressed: () async {
                      final error = await ref
                          .read(posCartProvider.notifier)
                          .setQuantity(
                            line.productId,
                            line.variantId,
                            line.quantity + 1,
                          );
                      if (error != null && context.mounted) _showError(error);
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.percent_outlined, size: 18),
                    tooltip: 'Line discount',
                    onPressed: () => _editLineDiscount(line),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline, size: 18),
                    tooltip: 'Remove item',
                    onPressed: () => ref
                        .read(posCartProvider.notifier)
                        .remove(line.productId, line.variantId),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _totalRow(String label, String value, {bool isSecondary = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: isSecondary ? AppText.bodySmall : AppText.body),
          Text(value, style: isSecondary ? AppText.bodySmall : AppText.body),
        ],
      ),
    );
  }
}

class _ProductCard extends StatelessWidget {
  final Product product;
  final int stockQty;
  final VoidCallback onTap;

  const _ProductCard({
    required this.product,
    required this.stockQty,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final low = stockQty <= product.reorderLevel;
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                product.name,
                style: AppText.body.copyWith(fontWeight: FontWeight.w600),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              Text(product.sku, style: AppText.caption),
              const Spacer(),
              Text(
                Money(product.sellingPricePaise).format(),
                style: AppText.h3,
              ),
              Wrap(
                spacing: AppSpacing.sm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Stock: $stockQty',
                    style: AppText.bodySmall.copyWith(
                      color: low ? AppColors.danger : AppColors.textSecondary,
                    ),
                  ),
                  if (low)
                    const StatusChip(label: 'LOW', color: AppColors.danger),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
