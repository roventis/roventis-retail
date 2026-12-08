import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roventis_retail/app/providers.dart';
import 'package:roventis_retail/core/checkout/discount_calculation.dart';
import 'package:roventis_retail/core/checkout/gst_calculation.dart';
import 'package:roventis_retail/core/database/app_database.dart';
import 'package:roventis_retail/features/pos/cart.dart';

import 'test_setup.dart';

/// Phase 3 cart tests against a seeded in-memory v3 database.
/// Demo products are tax-INCLUSIVE (seed profiles default isInclusive=true):
/// Tata Salt 1 kg sells at ₹28.00 incl. 5% GST (120 units in stock),
/// Coca-Cola 750 ml at ₹40.00 incl. 18% GST.
void main() {
  setUpAll(ensureSqlite3ForTests);

  late AppDatabase db;
  late ProviderContainer container;
  late Product salt;
  late Product coke;

  setUp(() async {
    db = AppDatabase.memory();
    await db.seedIfEmpty();
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);
    addTearDown(db.close);
    final products = await db.getActiveProducts();
    salt = products.firstWhere((p) => p.name == 'Tata Salt 1 kg');
    coke = products.firstWhere((p) => p.name == 'Coca-Cola 750 ml');
  });

  PosCartNotifier cart() => container.read(posCartProvider.notifier);
  PosCart state() => container.read(posCartProvider);

  group('POS cart (Phase 3)', () {
    test('adding the same product twice increments quantity', () async {
      expect(await cart().addProduct(salt), isNull);
      expect(await cart().addProduct(salt), isNull);

      expect(state().lines.length, 1);
      expect(state().lines.first.quantity, 2);
      expect(state().lines.first.name, 'Tata Salt 1 kg');
      expect(state().bill!.grandTotalPaise, 5600);
    });

    test('totals include the GST embedded in tax-inclusive prices', () async {
      expect(await cart().addProduct(coke), isNull);
      expect(await cart().addProduct(coke), isNull);

      final bill = state().bill!;
      expect(bill.subtotalPaise, 8000);
      // ₹80 at 18% inclusive contains ₹12.20 tax (8000 - 8000*10000/11800
      // rounded half-up = 8000 - 6780 = 1220), split CGST/SGST.
      expect(bill.totalTaxPaise, 1220);
      expect(bill.cgstPaise, 610);
      expect(bill.sgstPaise, 610);
      expect(bill.igstPaise, 0);
      expect(bill.itemCount, 2);
    });

    test('setQuantity(0) removes the line; clear empties the cart', () async {
      expect(await cart().addProduct(salt), isNull);
      expect(await cart().addProduct(salt), isNull);
      expect(await cart().addProduct(salt), isNull);

      expect(await cart().setQuantity(salt.id, null, 0), isNull);
      expect(state().lines, isEmpty);
      expect(state().bill, isNull);

      expect(await cart().addProduct(salt), isNull);
      final keyBeforeClear = state().idempotencyKey;
      cart().clear();
      expect(state().lines, isEmpty);
      expect(state().bill, isNull);
      // A cleared cart is a new logical sale: fresh idempotency key.
      expect(state().idempotencyKey, isNot(keyBeforeClear));
    });

    test('item and bill discounts reduce the total', () async {
      expect(await cart().addProduct(salt), isNull); // 2800
      expect(await cart().addProduct(coke), isNull); // 4000
      expect(state().bill!.grandTotalPaise, 6800);

      expect(
        cart().setItemDiscount(salt.id, null, const Discount.percent(1000)),
        isNull,
      );
      // Salt 10% off: 2800 -> 2520; total 2520 + 4000 = 6520.
      expect(state().bill!.grandTotalPaise, 6520);
      expect(state().bill!.itemDiscountPaise, 280);

      expect(cart().setBillDiscount(const Discount.fixed(520)), isNull);
      expect(state().bill!.grandTotalPaise, 6000);
      expect(state().bill!.billDiscountPaise, 520);
    });

    test('invalid discounts are rejected and keep the previous value', () {
      expect(
        cart().setBillDiscount(const Discount.fixed(-100)),
        'Discounts cannot be negative.',
      );
      expect(
        cart().setBillDiscount(const Discount.percent(10001)),
        'Percentage discount must be between 0% and 100%.',
      );
      expect(state().billDiscount.isNone, isTrue);
    });

    test('adding beyond available stock is rejected', () async {
      // Salt has 120 units in stock.
      for (var i = 0; i < 120; i++) {
        expect(await cart().addProduct(salt), isNull);
      }
      expect(state().lines.first.quantity, 120);
      final error = await cart().addProduct(salt);
      expect(error, contains('Not enough stock'));
      expect(state().lines.first.quantity, 120);

      expect(
        await cart().setQuantity(salt.id, null, 121),
        contains('Not enough stock'),
      );
      expect(state().lines.first.quantity, 120);
    });

    test('inter-state supply moves the tax to IGST', () async {
      expect(await cart().addProduct(salt), isNull);
      expect(state().bill!.cgstPaise, greaterThan(0));
      expect(state().bill!.igstPaise, 0);

      cart().setSupply(SupplyType.inter);
      expect(state().bill!.cgstPaise, 0);
      expect(state().bill!.sgstPaise, 0);
      // Salt ₹28 incl. 5% -> tax ₹1.33 as IGST.
      expect(state().bill!.igstPaise, 133);
      expect(state().bill!.grandTotalPaise, 2800);
    });

    test('idempotency key is stable across cart edits', () async {
      final key = state().idempotencyKey;
      expect(await cart().addProduct(salt), isNull);
      expect(state().idempotencyKey, key);
      expect(await cart().setQuantity(salt.id, null, 2), isNull);
      expect(state().idempotencyKey, key);
      expect(cart().setBillDiscount(const Discount.fixed(100)), isNull);
      expect(state().idempotencyKey, key);
    });
  });
}
