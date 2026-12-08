import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';
import '../../core/money/money.dart';

/// One line in the in-memory POS cart (Phase 1).
/// The cart is deliberately UI state only: nothing is written to the
/// database until the atomic checkout transaction lands in Phase 3.
class CartLine {
  final String productId;
  final String name;
  final String sku;
  final Money unitPrice; // selling price, tax-INCLUSIVE (per tax profile)
  final int taxRateBps;
  final int quantity;

  const CartLine({
    required this.productId,
    required this.name,
    required this.sku,
    required this.unitPrice,
    required this.taxRateBps,
    required this.quantity,
  });

  factory CartLine.fromProduct(Product product, {int taxRateBps = 0}) {
    return CartLine(
      productId: product.id,
      name: product.name,
      sku: product.sku,
      unitPrice: Money(product.sellingPricePaise),
      taxRateBps: taxRateBps,
      quantity: 1,
    );
  }

  Money get lineTotal => unitPrice * quantity;

  /// GST embedded in this tax-inclusive line total.
  Money get taxPortion => lineTotal.inclusiveTaxPortion(taxRateBps);

  CartLine copyWith({int? quantity}) => CartLine(
    productId: productId,
    name: name,
    sku: sku,
    unitPrice: unitPrice,
    taxRateBps: taxRateBps,
    quantity: quantity ?? this.quantity,
  );
}

class CartTotals {
  final Money subtotal; // tax-inclusive total
  final Money taxIncluded;
  final int itemCount;

  const CartTotals({
    required this.subtotal,
    required this.taxIncluded,
    required this.itemCount,
  });
}

class CartNotifier extends Notifier<List<CartLine>> {
  @override
  List<CartLine> build() => const [];

  void add(CartLine line) {
    final index = state.indexWhere((l) => l.productId == line.productId);
    if (index >= 0) {
      final updated = List<CartLine>.from(state);
      updated[index] = updated[index].copyWith(
        quantity: updated[index].quantity + 1,
      );
      state = updated;
    } else {
      state = [...state, line];
    }
  }

  void setQuantity(String productId, int quantity) {
    if (quantity <= 0) {
      remove(productId);
      return;
    }
    state = [
      for (final line in state)
        if (line.productId == productId)
          line.copyWith(quantity: quantity)
        else
          line,
    ];
  }

  void remove(String productId) {
    state = state.where((l) => l.productId != productId).toList();
  }

  void clear() => state = const [];

  CartTotals get totals {
    var subtotal = const Money.zero();
    var tax = const Money.zero();
    var count = 0;
    for (final line in state) {
      subtotal += line.lineTotal;
      tax += line.taxPortion;
      count += line.quantity;
    }
    return CartTotals(subtotal: subtotal, taxIncluded: tax, itemCount: count);
  }
}

final cartProvider = NotifierProvider<CartNotifier, List<CartLine>>(
  CartNotifier.new,
);
