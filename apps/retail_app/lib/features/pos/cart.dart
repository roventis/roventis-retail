import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../app/providers.dart';
import '../../core/checkout/cart_calculation.dart';
import '../../core/checkout/discount_calculation.dart';
import '../../core/checkout/gst_calculation.dart';
import '../../core/database/app_database.dart';
import '../../core/money/money.dart';
import '../checkout/checkout_service.dart';

/// One line in the Phase 3 POS cart.
///
/// The line snapshots the price and tax that applied when the product was
/// added, so the cashier sees a stable bill — but the checkout service
/// re-reads live product/variant/tax rows inside its transaction and
/// recalculates, so a price or profile edit between "add to cart" and
/// "charge" is caught there, never silently honoured.
///
/// Variant stock limitation: variant stock is NOT tracked independently
/// in Phase 3. All variants of a product draw from the parent product's
/// stock pool (the stock movement records the parent product id). The
/// cart therefore validates variant quantities against the parent
/// product's stock, and never claims a separate variant balance.
class PosCartLine {
  final String productId;
  final String? variantId;
  final String name; // display name, e.g. "Tata Salt 1 kg — 500 g pack"
  final String sku;
  final String? hsn;
  final Money unitPrice; // selling price, per the line's tax profile
  final TaxSnapshot tax;
  final int quantity;
  final Discount itemDiscount;

  const PosCartLine({
    required this.productId,
    this.variantId,
    required this.name,
    required this.sku,
    required this.hsn,
    required this.unitPrice,
    required this.tax,
    required this.quantity,
    this.itemDiscount = const Discount.none(),
  });

  PosCartLine copyWith({int? quantity, Discount? itemDiscount}) => PosCartLine(
    productId: productId,
    variantId: variantId,
    name: name,
    sku: sku,
    hsn: hsn,
    unitPrice: unitPrice,
    tax: tax,
    quantity: quantity ?? this.quantity,
    itemDiscount: itemDiscount ?? this.itemDiscount,
  );

  CartLineInput toInput() => CartLineInput(
    productId: productId,
    variantId: variantId,
    productName: name,
    sku: sku,
    hsn: hsn,
    unitPricePaise: unitPrice.paise,
    quantity: quantity,
    tax: tax,
    itemDiscount: itemDiscount,
  );
}

/// The whole POS cart: lines, bill discount, supply type, customer
/// details, the stable idempotency key, and the bill calculated from
/// them (in the notifier, never in a widget build).
class PosCart {
  final List<PosCartLine> lines;
  final Discount billDiscount;
  final SupplyType supply;
  final String customerName;
  final String? customerStateCode;
  final String idempotencyKey;
  final BillCalculation? bill; // null while the cart is empty

  const PosCart({
    required this.lines,
    required this.billDiscount,
    required this.supply,
    required this.customerName,
    required this.customerStateCode,
    required this.idempotencyKey,
    required this.bill,
  });

  factory PosCart.empty() => PosCart(
    lines: const [],
    billDiscount: const Discount.none(),
    supply: SupplyType.intra,
    customerName: '',
    customerStateCode: null,
    idempotencyKey: const Uuid().v4(),
    bill: null,
  );

  bool get isEmpty => lines.isEmpty;

  bool get hasVariantLines => lines.any((l) => l.variantId != null);

  PosCart copyWith({
    List<PosCartLine>? lines,
    Discount? billDiscount,
    SupplyType? supply,
    String? customerName,
    String? customerStateCode,
    BillCalculation? bill,
  }) => PosCart(
    lines: lines ?? this.lines,
    billDiscount: billDiscount ?? this.billDiscount,
    supply: supply ?? this.supply,
    customerName: customerName ?? this.customerName,
    customerStateCode: customerStateCode ?? this.customerStateCode,
    idempotencyKey: idempotencyKey,
    bill: bill ?? this.bill,
  );

  /// Build the checkout request for this cart. Prices/tax are NOT
  /// trusted from here — the service re-reads them live; only identity,
  /// quantity and discounts travel in.
  CheckoutRequest toRequest({required List<PaymentInput> payments}) {
    return CheckoutRequest(
      idempotencyKey: idempotencyKey,
      lines: [
        for (final line in lines)
          CheckoutLineInput(
            productId: line.productId,
            variantId: line.variantId,
            quantity: line.quantity,
            itemDiscount: line.itemDiscount,
          ),
      ],
      billDiscount: billDiscount,
      supply: supply,
      customerName: customerName.trim().isEmpty ? null : customerName.trim(),
      customerStateCode: customerStateCode,
      payments: payments,
    );
  }
}

/// Active tax profiles as snapshots, keyed by profile id. The POS cart
/// needs the full split (CGST/SGST/IGST, inclusive flag), not just the
/// rate — the old Phase 1 `taxRatesProvider` cannot supply that.
final taxSnapshotsProvider = FutureProvider<Map<String, TaxSnapshot>>((
  ref,
) async {
  final db = ref.watch(databaseProvider);
  final profiles = await db.getTaxProfiles();
  return {
    for (final t in profiles.where((t) => t.isActive))
      t.id: TaxSnapshot(
        profileId: t.id,
        profileName: t.name,
        rateBps: t.rateBps,
        cgstBps: t.cgstBps,
        sgstBps: t.sgstBps,
        igstBps: t.igstBps,
        isInclusive: t.isInclusive,
      ),
  };
});

class PosCartNotifier extends Notifier<PosCart> {
  @override
  PosCart build() => PosCart.empty();

  BillCalculation? _calculate(
    List<PosCartLine> lines,
    Discount billDiscount,
    SupplyType supply,
  ) {
    if (lines.isEmpty) return null;
    return calculateBill(
      lines: [for (final l in lines) l.toInput()],
      billDiscount: billDiscount,
      supply: supply,
    );
  }

  // Builds the state directly (not via copyWith): when the cart empties,
  // the bill must become null, and copyWith's `bill ?? this.bill` would
  // keep a stale bill instead.
  PosCart _withLines(List<PosCartLine> lines) => PosCart(
    lines: lines,
    billDiscount: state.billDiscount,
    supply: state.supply,
    customerName: state.customerName,
    customerStateCode: state.customerStateCode,
    idempotencyKey: state.idempotencyKey,
    bill: _calculate(lines, state.billDiscount, state.supply),
  );

  Future<int> _stockUnits(String productId) async {
    final db = ref.read(databaseProvider);
    final stock = await db.stockByProduct();
    return (stock[productId] ?? 0) ~/ 1000;
  }

  int _inCartUnits(String productId) => state.lines
      .where((l) => l.productId == productId)
      .fold<int>(0, (a, l) => a + l.quantity);

  /// Add one unit of [product] (or [variant]) to the cart. Merges with
  /// an existing identical line. Returns a cashier-safe error message,
  /// or null on success. Validates: product/variant active, tax profile
  /// present where required, and stock (parent pool for variants).
  Future<String?> addProduct(Product product, {ProductVariant? variant}) async {
    if (!product.isActive) {
      return '${product.name} is archived and cannot be sold.';
    }
    if (variant != null && !variant.isActive) {
      return '${variant.name} is archived and cannot be sold.';
    }
    final taxMap = await ref.read(taxSnapshotsProvider.future);
    final TaxSnapshot tax;
    if (product.taxProfileId == null) {
      tax = TaxSnapshot.zero;
    } else {
      final snapshot = taxMap[product.taxProfileId];
      if (snapshot == null) {
        return 'The tax profile for ${product.name} is missing or '
            'inactive. Fix the product before selling it.';
      }
      tax = snapshot;
    }

    final available = await _stockUnits(product.id);
    final inCart = _inCartUnits(product.id);
    if (inCart + 1 > available) {
      return 'Not enough stock for ${product.name}: '
          '${inCart + 1} requested, $available available.';
    }

    final line = PosCartLine(
      productId: product.id,
      variantId: variant?.id,
      name: variant == null
          ? product.name
          : '${product.name} — ${variant.name}',
      sku: variant?.sku ?? product.sku,
      hsn: product.hsn,
      unitPrice: Money(variant?.sellingPricePaise ?? product.sellingPricePaise),
      tax: tax,
      quantity: 1,
    );
    final index = state.lines.indexWhere(
      (l) => l.productId == line.productId && l.variantId == line.variantId,
    );
    if (index >= 0) {
      final updated = List<PosCartLine>.from(state.lines);
      updated[index] = updated[index].copyWith(
        quantity: updated[index].quantity + 1,
      );
      state = _withLines(updated);
    } else {
      state = _withLines([...state.lines, line]);
    }
    return null;
  }

  /// Resolve a scanned barcode to its product (and variant, when the
  /// barcode belongs to one) and add it. Returns a cashier-safe error
  /// message, or null on success.
  Future<String?> addByBarcode(String code) async {
    final db = ref.read(databaseProvider);
    final product = await db.findProductByBarcode(code);
    if (product == null) {
      return 'No product for barcode $code';
    }
    final variant = await db.findVariantByBarcode(code);
    return addProduct(product, variant: variant);
  }

  /// Set a line's quantity. Returns an error message when the new
  /// quantity exceeds available stock; quantity <= 0 removes the line.
  Future<String?> setQuantity(
    String productId,
    String? variantId,
    int quantity,
  ) async {
    final index = state.lines.indexWhere(
      (l) => l.productId == productId && l.variantId == variantId,
    );
    if (index < 0) return null;
    if (quantity <= 0) {
      remove(productId, variantId);
      return null;
    }
    final available = await _stockUnits(productId);
    final others = _inCartUnits(productId) - state.lines[index].quantity;
    if (others + quantity > available) {
      return 'Not enough stock for ${state.lines[index].name}: '
          '$quantity requested, ${available - others} available.';
    }
    final updated = List<PosCartLine>.from(state.lines);
    updated[index] = updated[index].copyWith(quantity: quantity);
    state = _withLines(updated);
    return null;
  }

  void remove(String productId, String? variantId) {
    state = _withLines(
      state.lines
          .where((l) => !(l.productId == productId && l.variantId == variantId))
          .toList(),
    );
  }

  /// Set a line's item discount. Returns an error message for an
  /// invalid discount (negative, or percent outside 0–100%); the
  /// previous discount is kept in that case.
  String? setItemDiscount(
    String productId,
    String? variantId,
    Discount discount,
  ) {
    final error = _validateDiscount(discount);
    if (error != null) return error;
    state = _withLines([
      for (final line in state.lines)
        if (line.productId == productId && line.variantId == variantId)
          line.copyWith(itemDiscount: discount)
        else
          line,
    ]);
    return null;
  }

  /// Set the bill-level discount. Returns an error message for an
  /// invalid discount; the previous discount is kept in that case.
  String? setBillDiscount(Discount discount) {
    final error = _validateDiscount(discount);
    if (error != null) return error;
    state = state.copyWith(
      billDiscount: discount,
      bill: _calculate(state.lines, discount, state.supply),
    );
    return null;
  }

  String? _validateDiscount(Discount discount) {
    if (discount.type == DiscountType.fixedPaise && discount.value < 0) {
      return 'Discounts cannot be negative.';
    }
    if (discount.type == DiscountType.percentBps &&
        (discount.value < 0 || discount.value > 10000)) {
      return 'Percentage discount must be between 0% and 100%.';
    }
    return null;
  }

  void setSupply(SupplyType supply) {
    state = state.copyWith(
      supply: supply,
      bill: _calculate(state.lines, state.billDiscount, supply),
    );
  }

  void setCustomerName(String name) {
    state = state.copyWith(customerName: name);
  }

  void setCustomerStateCode(String? code) {
    final trimmed = code?.trim();
    state = state.copyWith(
      customerStateCode: trimmed == null || trimmed.isEmpty ? null : trimmed,
    );
  }

  /// Empty the cart and start a fresh logical sale: a NEW idempotency
  /// key, so the next sale can never be confused with this one. The key
  /// is deliberately NOT rotated on checkout failure — a retry of the
  /// same cart reuses it, and the service returns the original sale.
  void clear() => state = PosCart.empty();
}

final posCartProvider = NotifierProvider<PosCartNotifier, PosCart>(
  PosCartNotifier.new,
);
