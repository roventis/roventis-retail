import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roventis_retail/core/money/money.dart';
import 'package:roventis_retail/features/pos/cart.dart';

void main() {
  group('Cart (Phase 1, in-memory)', () {
    test('adding the same product twice increments quantity', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final cart = container.read(cartProvider.notifier);

      const line = CartLine(
        productId: 'p1',
        name: 'Tata Salt 1 kg',
        sku: 'TATA-SALT-1KG',
        unitPrice: Money(2800),
        taxRateBps: 500,
        quantity: 1,
      );
      cart.add(line);
      cart.add(line);

      final state = container.read(cartProvider);
      expect(state.length, 1);
      expect(state.first.quantity, 2);
      expect(state.first.lineTotal, const Money(5600));
    });

    test('totals include the GST embedded in tax-inclusive prices', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final cart = container.read(cartProvider.notifier);

      cart.add(
        const CartLine(
          productId: 'p1',
          name: 'Coca-Cola 750 ml',
          sku: 'COKE-750ML',
          unitPrice: Money(4000),
          taxRateBps: 1800,
          quantity: 2,
        ),
      );
      final totals = cart.totals;
      expect(totals.subtotal, const Money(8000));
      // ₹80 at 18% inclusive contains ₹12.20 tax (8000 - 8000*10000/11800
      // rounded half-up = 8000 - 6780 = 1220).
      expect(totals.taxIncluded, const Money(1220));
      expect(totals.itemCount, 2);
    });

    test('setQuantity(0) removes the line; clear empties the cart', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final cart = container.read(cartProvider.notifier);

      cart.add(
        const CartLine(
          productId: 'p1',
          name: 'Sugar 1 kg',
          sku: 'SUGAR-1KG',
          unitPrice: Money(4800),
          taxRateBps: 500,
          quantity: 3,
        ),
      );
      cart.setQuantity('p1', 0);
      expect(container.read(cartProvider), isEmpty);

      cart.add(
        const CartLine(
          productId: 'p1',
          name: 'Sugar 1 kg',
          sku: 'SUGAR-1KG',
          unitPrice: Money(4800),
          taxRateBps: 500,
          quantity: 1,
        ),
      );
      cart.clear();
      expect(container.read(cartProvider), isEmpty);
      expect(cart.totals.subtotal, const Money(0));
    });
  });
}
