import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme/tokens.dart';
import '../../core/database/app_database.dart';
import '../../shared/widgets/app_widgets.dart';
import 'cart.dart';

/// Cashier screen — Phase 1: interface + in-memory cart only.
/// Checkout is NOT functional until Phase 3 (atomic transaction, invoice
/// numbering, stock deduction). The checkout button says so explicitly.
class PosPage extends ConsumerStatefulWidget {
  const PosPage({super.key});

  @override
  ConsumerState<PosPage> createState() => _PosPageState();
}

class _PosPageState extends ConsumerState<PosPage> {
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  String _query = '';
  String? _categoryFilter;

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _showCheckoutNotReady() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Checkout arrives in Phase 3'),
        content: const Text(
          'The cart, totals and tax shown here are live calculations from '
          'the product database. Completing a sale — invoice numbering, '
          'payment recording and stock deduction in one atomic transaction — '
          'is Phase 3 work and is intentionally not wired up yet, so no '
          'sale can be recorded by mistake.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(databaseProvider);
    final cart = ref.watch(cartProvider);
    final totals = ref.read(cartProvider.notifier).totals;
    final isWide = MediaQuery.of(context).size.width >= AppBreakpoints.tablet;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.f2): () =>
            _searchFocus.requestFocus(),
        const SingleActivator(LogicalKeyboardKey.f4): _showCheckoutNotReady,
        const SingleActivator(LogicalKeyboardKey.enter, control: true):
            _showCheckoutNotReady,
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
                  label: 'DEMO — NO CHECKOUT',
                  color: AppColors.warning,
                ),
              ),
            ],
          ),
          body: isWide
              ? _buildDesktop(context, db, cart, totals)
              : _buildMobile(context, db, cart, totals),
        ),
      ),
    );
  }

  Widget _buildDesktop(
    BuildContext context,
    AppDatabase db,
    List<CartLine> cart,
    CartTotals totals,
  ) {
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
          child: _cartPane(context, cart, totals),
        ),
      ],
    );
  }

  Widget _buildMobile(
    BuildContext context,
    AppDatabase db,
    List<CartLine> cart,
    CartTotals totals,
  ) {
    // No Expanded widgets inside the scroll view: the cart pane renders
    // in compact (fixed-height) mode on mobile.
    return SingleChildScrollView(
      child: Column(
        children: [
          SizedBox(height: 420, child: _productPane(context, db)),
          _cartPane(context, cart, totals, expand: false),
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
              final product = await db.findProductByBarcode(code);
              if (product == null) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('No product for barcode $code')),
                  );
                }
                return;
              }
              final rates = await ref.read(taxRatesProvider.future);
              ref
                  .read(cartProvider.notifier)
                  .add(
                    CartLine.fromProduct(
                      product,
                      taxRateBps: rates[product.taxProfileId] ?? 0,
                    ),
                  );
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
                          onTap: () async {
                            final rates = await ref.read(
                              taxRatesProvider.future,
                            );
                            ref
                                .read(cartProvider.notifier)
                                .add(
                                  CartLine.fromProduct(
                                    p,
                                    taxRateBps: rates[p.taxProfileId] ?? 0,
                                  ),
                                );
                          },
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

  Widget _cartPane(
    BuildContext context,
    List<CartLine> cart,
    CartTotals totals, {
    bool expand = true,
  }) {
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
                    : () => ref.read(cartProvider.notifier).clear(),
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
          const Divider(),
          _totalRow('Subtotal', totals.subtotal.format()),
          _totalRow(
            'GST included',
            totals.taxIncluded.format(),
            isSecondary: true,
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('TOTAL', style: AppText.h2),
              Text(totals.subtotal.format(), style: AppText.moneyLarge),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            label: 'Charge  •  F4',
            icon: Icons.payments_outlined,
            onPressed: cart.isEmpty ? null : _showCheckoutNotReady,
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

  Widget _cartList(List<CartLine> cart) {
    return ListView.separated(
      itemCount: cart.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final line = cart[i];
        return ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(line.name, style: AppText.body),
          subtitle: Text(
            '${line.unitPrice.format()} × ${line.quantity}',
            style: AppText.bodySmall,
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                icon: const Icon(Icons.remove),
                tooltip: 'Decrease quantity',
                onPressed: () => ref
                    .read(cartProvider.notifier)
                    .setQuantity(line.productId, line.quantity - 1),
              ),
              Text('${line.quantity}', style: AppText.body),
              IconButton(
                icon: const Icon(Icons.add),
                tooltip: 'Increase quantity',
                onPressed: () => ref
                    .read(cartProvider.notifier)
                    .setQuantity(line.productId, line.quantity + 1),
              ),
              Text(
                line.lineTotal.format(),
                style: AppText.body.copyWith(fontWeight: FontWeight.w600),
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
                '₹${(product.sellingPricePaise / 100).toStringAsFixed(2)}',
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
