import 'dart:io';
import 'dart:isolate';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:roventis_retail/core/checkout/discount_calculation.dart';
import 'package:roventis_retail/core/checkout/gst_calculation.dart';
import 'package:roventis_retail/core/database/app_database.dart';
import 'package:roventis_retail/features/checkout/checkout_service.dart';
import 'package:roventis_retail/features/checkout/receipt.dart';
import 'package:uuid/uuid.dart';

import 'test_setup.dart';

/// CheckoutService tests against a seeded in-memory v3 database.
/// Demo products are tax-INCLUSIVE (seed profiles default isInclusive=true):
/// Tata Salt 1 kg sells at ₹28.00 incl. 5% GST (120 units in stock),
/// Tata Gold Tea 250 g at ₹155.00 incl. 5% GST.
/// Runs one checkout in a fresh isolate against the file database at
/// args['path']. Returns {'ok': true, 'invoice': ...} or
/// {'ok': false, 'code': ...}. Used by the two-connection concurrency test.
Future<Map<String, Object?>> isolatedCheckout(Map<String, String> args) async {
  ensureSqlite3ForTests();
  // Open a fresh connection, recreating it if the first open races the
  // other isolate's writer: Drift caches a failed open/migration on the
  // connection object permanently, so a poisoned connection can never
  // recover by retrying — only a fresh connection can. (The app itself
  // opens its single connection once at startup, so this race only
  // exists in this two-connection test.)
  Future<AppDatabase> openConnection() async {
    var db = AppDatabase.file(File(args['path']!));
    for (var attempt = 0; ; attempt++) {
      try {
        await db.getStore(); // forces open + migrations
        return db;
      } on SqliteException catch (e) {
        if (e.resultCode != 5 || attempt == 49) rethrow;
        await db.close().catchError((_) {});
        db = AppDatabase.file(File(args['path']!));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  }

  // Up to 3 rounds: if a checkout fails with a busy error after the
  // service's own retries, the connection itself is wedged (Drift state
  // left by racing an open — a fresh connection recovers, a retry on the
  // same connection never does; verified by experiment). Abandon it and
  // retry the checkout on a fresh connection.
  for (var round = 0; round < 3; round++) {
    final db = await openConnection();
    try {
      final result = await CheckoutService(db).completeCheckout(
        CheckoutRequest(
          idempotencyKey: args['key']!,
          lines: [
            CheckoutLineInput(productId: args['productId']!, quantity: 120),
          ],
          payments: const [
            PaymentInput(method: PaymentMethod.cash, amountPaise: 336000),
          ],
        ),
      );
      return {'ok': true, 'invoice': result.sale.invoiceNumber};
    } on CheckoutException catch (e) {
      return {'ok': false, 'code': e.code};
    } on SqliteException catch (e) {
      if (round == 2) {
        return {'ok': false, 'code': 'error', 'error': e.toString()};
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    } finally {
      await db.close().catchError((_) {});
    }
  }
  return {'ok': false, 'code': 'error'};
}

void main() {
  setUpAll(ensureSqlite3ForTests);

  late AppDatabase db;
  late CheckoutService checkout;
  late Product salt;
  late Product tea;

  setUp(() async {
    db = AppDatabase.memory();
    await db.seedIfEmpty();
    checkout = CheckoutService(db);
    final products = await db.getActiveProducts();
    salt = products.firstWhere((p) => p.name == 'Tata Salt 1 kg');
    tea = products.firstWhere((p) => p.name == 'Tata Gold Tea 250 g');
  });

  tearDown(() async {
    await db.close();
  });

  CheckoutRequest request({
    required String key,
    required List<CheckoutLineInput> lines,
    Discount billDiscount = const Discount.none(),
    SupplyType supply = SupplyType.intra,
    String? customerStateCode,
    required List<PaymentInput> payments,
    DateTime? at,
  }) => CheckoutRequest(
    idempotencyKey: key,
    lines: lines,
    billDiscount: billDiscount,
    supply: supply,
    customerStateCode: customerStateCode,
    payments: payments,
    at: at,
  );

  /// Tata Salt: 2800 paise incl. 5% -> taxable 2667, tax 133.
  /// (net = round(2800*10000/10500) = 2667; tax = 2800-2667 = 133;
  /// CGST = round(133*250/500) = 67, SGST = 66.)
  test('cash sale persists sale, items, payments, stock and audit', () async {
    final completed = await checkout.completeCheckout(
      request(
        key: 'key-1',
        lines: [CheckoutLineInput(productId: salt.id, quantity: 2)],
        payments: const [
          PaymentInput(method: PaymentMethod.cash, amountPaise: 5600),
        ],
        at: DateTime.utc(2026, 12, 8, 10, 0),
      ),
    );

    expect(completed.sale.invoiceNumber, 'RVT/2026-27/000001');
    expect(completed.sale.financialYear, '2026-27');
    // Tax is computed on the LINE net (5600), not per unit: taxable 5333,
    // tax 267 (CGST 134 + SGST 133).
    expect(completed.sale.grandTotalPaise, 5600);
    expect(completed.sale.subtotalPaise, 5600);
    expect(completed.sale.taxablePaise, 5333);
    expect(completed.sale.cgstPaise, 134);
    expect(completed.sale.sgstPaise, 133);
    expect(completed.sale.totalTaxPaise, 267);
    expect(completed.sale.paidPaise, 5600);
    expect(completed.sale.paymentStatus, 'paid');
    expect(completed.sale.saleStatus, 'completed');
    expect(completed.changeDuePaise, 0);

    expect(completed.items.length, 1);
    final item = completed.items.first;
    expect(item.productName, 'Tata Salt 1 kg');
    expect(item.sku, salt.sku);
    expect(item.quantityMilli, 2000);
    expect(item.unitPricePaise, 2800);
    expect(item.rateBps, 500);
    expect(item.hsn, salt.hsn);
    expect(item.lineTotalPaise, 5600);

    expect(completed.payments.length, 1);
    expect(completed.payments.first.method, 'cash');
    expect(completed.payments.first.amountPaise, 5600);
    expect(completed.payments.first.confirmationType, 'manual');

    // Stock deducted: 120 -> 118 units.
    expect(await db.stockBalanceMilli(salt.id), 118000);
    final movements = await db.select(db.stockMovements).get();
    final saleMovement = movements.firstWhere((m) => m.movementType == 'sale');
    expect(saleMovement.quantityDeltaMilli, -2000);
    expect(saleMovement.balanceAfterMilli, 118000);
    expect(saleMovement.referenceType, 'sale');
    expect(saleMovement.referenceId, completed.sale.id);

    final audit = await db.auditForEntity('sale', completed.sale.id);
    expect(audit.any((a) => a.action == 'sale_completed'), isTrue);
  });

  test('invoice numbers sequence within a financial year', () async {
    Future<String> sell(String key) async {
      final c = await checkout.completeCheckout(
        request(
          key: key,
          lines: [CheckoutLineInput(productId: salt.id, quantity: 1)],
          payments: const [
            PaymentInput(method: PaymentMethod.cash, amountPaise: 2800),
          ],
          at: DateTime.utc(2026, 12, 8, 10, 0),
        ),
      );
      return c.sale.invoiceNumber;
    }

    expect(await sell('k-1'), 'RVT/2026-27/000001');
    expect(await sell('k-2'), 'RVT/2026-27/000002');
    expect(await sell('k-3'), 'RVT/2026-27/000003');
    // A new financial year restarts the sequence.
    final nextFy = await checkout.completeCheckout(
      request(
        key: 'k-4',
        lines: [CheckoutLineInput(productId: salt.id, quantity: 1)],
        payments: const [
          PaymentInput(method: PaymentMethod.cash, amountPaise: 2800),
        ],
        at: DateTime.utc(2027, 4, 1, 10, 0),
      ),
    );
    expect(nextFy.sale.invoiceNumber, 'RVT/2027-28/000001');
  });

  test('duplicate idempotency key returns the original sale', () async {
    final first = await checkout.completeCheckout(
      request(
        key: 'dup-key',
        lines: [CheckoutLineInput(productId: salt.id, quantity: 1)],
        payments: const [
          PaymentInput(method: PaymentMethod.cash, amountPaise: 2800),
        ],
      ),
    );
    final second = await checkout.completeCheckout(
      request(
        key: 'dup-key',
        lines: [CheckoutLineInput(productId: salt.id, quantity: 1)],
        payments: const [
          PaymentInput(method: PaymentMethod.cash, amountPaise: 2800),
        ],
      ),
    );
    expect(second.sale.id, first.sale.id);
    expect(second.sale.invoiceNumber, first.sale.invoiceNumber);
    // Only one sale, one stock deduction, no consumed extra invoice number.
    expect((await db.select(db.sales).get()).length, 1);
    expect(await db.stockBalanceMilli(salt.id), 119000);
    final third = await checkout.completeCheckout(
      request(
        key: 'fresh-key',
        lines: [CheckoutLineInput(productId: salt.id, quantity: 1)],
        payments: const [
          PaymentInput(method: PaymentMethod.cash, amountPaise: 2800),
        ],
      ),
    );
    expect(third.sale.invoiceNumber, 'RVT/2026-27/000002');
  });

  test(
    'excess cash returns change; split payment records all methods',
    () async {
      // 1 tea @ ₹155 incl 5%: taxable 14762, tax 738 (CGST 369 + SGST 369).
      final completed = await checkout.completeCheckout(
        request(
          key: 'split-1',
          lines: [CheckoutLineInput(productId: tea.id, quantity: 1)],
          payments: const [
            PaymentInput(method: PaymentMethod.cash, amountPaise: 10000),
            PaymentInput(
              method: PaymentMethod.upi,
              amountPaise: 4000,
              reference: 'UPI-REF-1',
            ),
            PaymentInput(method: PaymentMethod.card, amountPaise: 1500),
          ],
        ),
      );
      expect(completed.sale.grandTotalPaise, 15500);
      expect(completed.sale.taxablePaise, 14762);
      expect(completed.sale.cgstPaise, 369);
      expect(completed.sale.sgstPaise, 369);
      expect(completed.payments.length, 3);
      expect(
        completed.payments.firstWhere((p) => p.method == 'upi').reference,
        'UPI-REF-1',
      );
      // Cash share due: 15500 - 5500 = 10000; cash tendered 10000 -> no change.
      expect(completed.changeDuePaise, 0);

      final overpaid = await checkout.completeCheckout(
        request(
          key: 'split-2',
          lines: [CheckoutLineInput(productId: salt.id, quantity: 1)],
          payments: const [
            PaymentInput(method: PaymentMethod.cash, amountPaise: 6000),
          ],
        ),
      );
      // Bill ₹28, cash ₹60 -> ₹32 change.
      expect(overpaid.changeDuePaise, 3200);
      expect(overpaid.sale.paidPaise, 2800);
    },
  );

  test(
    'inter-state sale uses IGST and requires a customer state code',
    () async {
      final completed = await checkout.completeCheckout(
        request(
          key: 'igst-1',
          lines: [CheckoutLineInput(productId: tea.id, quantity: 1)],
          supply: SupplyType.inter,
          customerStateCode: '27', // Maharashtra
          payments: const [
            PaymentInput(method: PaymentMethod.upi, amountPaise: 15500),
          ],
        ),
      );
      expect(completed.sale.igstPaise, 738);
      expect(completed.sale.cgstPaise, 0);
      expect(completed.sale.sgstPaise, 0);
      expect(completed.sale.customerStateCode, '27');
      expect(completed.sale.storeStateCode, '29'); // from demo GSTIN
      expect(completed.sale.supplyType, 'inter');

      expect(
        () => checkout.completeCheckout(
          request(
            key: 'igst-2',
            lines: [CheckoutLineInput(productId: tea.id, quantity: 1)],
            supply: SupplyType.inter,
            payments: const [
              PaymentInput(method: PaymentMethod.upi, amountPaise: 15500),
            ],
          ),
        ),
        throwsA(
          isA<CheckoutException>().having(
            (e) => e.code,
            'code',
            'missing_customer_state',
          ),
        ),
      );
    },
  );

  test('insufficient stock fails with no partial records', () async {
    // Salt has 120 units; ask for 121.
    await expectLater(
      () => checkout.completeCheckout(
        request(
          key: 'stock-1',
          lines: [CheckoutLineInput(productId: salt.id, quantity: 121)],
          payments: const [
            PaymentInput(method: PaymentMethod.cash, amountPaise: 338800),
          ],
        ),
      ),
      throwsA(
        isA<CheckoutException>().having(
          (e) => e.code,
          'code',
          'insufficient_stock',
        ),
      ),
    );
    expect((await db.select(db.sales).get()).isEmpty, isTrue);
    expect((await db.select(db.saleItems).get()).isEmpty, isTrue);
    expect((await db.select(db.payments).get()).isEmpty, isTrue);
    expect(await db.stockBalanceMilli(salt.id), 120000);
    final saleMovements = await (db.select(
      db.stockMovements,
    )..where((m) => m.movementType.equals('sale'))).get();
    expect(saleMovements.length, 0);
  });

  test('payment total mismatch fails with no partial records', () async {
    // Cash ₹20 for a ₹28 bill: underpaid.
    await expectLater(
      () => checkout.completeCheckout(
        request(
          key: 'pay-1',
          lines: [CheckoutLineInput(productId: salt.id, quantity: 1)],
          payments: const [
            PaymentInput(method: PaymentMethod.cash, amountPaise: 2000),
          ],
        ),
      ),
      throwsA(
        isA<CheckoutException>().having(
          (e) => e.code,
          'code',
          'payment_mismatch',
        ),
      ),
    );
    expect((await db.select(db.sales).get()).isEmpty, isTrue);
    expect(await db.stockBalanceMilli(salt.id), 120000);
  });

  test('archived product cannot be sold', () async {
    await (db.update(db.products)..where((p) => p.id.equals(salt.id))).write(
      const ProductsCompanion(isActive: Value(false)),
    );
    await expectLater(
      () => checkout.completeCheckout(
        request(
          key: 'arch-1',
          lines: [CheckoutLineInput(productId: salt.id, quantity: 1)],
          payments: const [
            PaymentInput(method: PaymentMethod.cash, amountPaise: 2800),
          ],
        ),
      ),
      throwsA(
        isA<CheckoutException>().having(
          (e) => e.code,
          'code',
          'product_archived',
        ),
      ),
    );
    expect((await db.select(db.sales).get()).isEmpty, isTrue);
  });

  test('rollback: failure after sale insert leaves nothing behind', () async {
    checkout.failureInjection = CheckoutFailurePoint.afterSale;
    await expectLater(
      () => checkout.completeCheckout(
        request(
          key: 'rb-1',
          lines: [CheckoutLineInput(productId: salt.id, quantity: 1)],
          payments: const [
            PaymentInput(method: PaymentMethod.cash, amountPaise: 2800),
          ],
        ),
      ),
      throwsA(isA<CheckoutException>()),
    );
    expect((await db.select(db.sales).get()).isEmpty, isTrue);
    expect((await db.select(db.saleItems).get()).isEmpty, isTrue);
    expect((await db.select(db.payments).get()).isEmpty, isTrue);
    expect(await db.stockBalanceMilli(salt.id), 120000);
    // No invoice number consumed: the next sale is 000001.
    checkout.failureInjection = CheckoutFailurePoint.none;
    final ok = await checkout.completeCheckout(
      request(
        key: 'rb-2',
        lines: [CheckoutLineInput(productId: salt.id, quantity: 1)],
        payments: const [
          PaymentInput(method: PaymentMethod.cash, amountPaise: 2800),
        ],
      ),
    );
    expect(ok.sale.invoiceNumber, 'RVT/2026-27/000001');
  });

  test(
    'rollback: failure after stock movements leaves nothing behind',
    () async {
      for (final point in [
        CheckoutFailurePoint.afterItems,
        CheckoutFailurePoint.afterPayments,
        CheckoutFailurePoint.afterStock,
      ]) {
        checkout.failureInjection = point;
        await expectLater(
          () => checkout.completeCheckout(
            request(
              key: 'rb-$point',
              lines: [CheckoutLineInput(productId: salt.id, quantity: 1)],
              payments: const [
                PaymentInput(method: PaymentMethod.cash, amountPaise: 2800),
              ],
            ),
          ),
          throwsA(isA<CheckoutException>()),
        );
        expect((await db.select(db.sales).get()).isEmpty, isTrue);
        expect((await db.select(db.saleItems).get()).isEmpty, isTrue);
        expect((await db.select(db.payments).get()).isEmpty, isTrue);
        expect(await db.stockBalanceMilli(salt.id), 120000);
      }
      checkout.failureInjection = CheckoutFailurePoint.none;
    },
  );

  test('bill discount and item discount persist on sale and items', () async {
    // 2 salt @ ₹28 incl 5% with ₹5/item discount + 10% bill discount.
    final completed = await checkout.completeCheckout(
      request(
        key: 'disc-1',
        lines: [
          CheckoutLineInput(
            productId: salt.id,
            quantity: 2,
            itemDiscount: const Discount.fixed(500),
          ),
        ],
        billDiscount: const Discount.percent(1000),
        payments: const [
          PaymentInput(method: PaymentMethod.cash, amountPaise: 4590),
        ],
      ),
    );
    // Gross 5600, item discount 500 -> net 5100; bill 10% = 510 ->
    // net 4590; tax = 4590 - round(4590*10000/10500) = 4590 - 4371 = 219.
    expect(completed.sale.subtotalPaise, 5600);
    expect(completed.sale.itemDiscountPaise, 500);
    expect(completed.sale.billDiscountPaise, 510);
    expect(completed.sale.taxablePaise, 4371);
    expect(completed.sale.totalTaxPaise, 219);
    expect(completed.sale.grandTotalPaise, 4590);
    expect(completed.items.first.discountPaise, 1010); // 500 + 510
  });

  test('concurrent checkouts for the last units: exactly one wins', () async {
    // Salt has 120 units; two checkouts of 120 each on the same database.
    Future<Object> attempt(String key) async {
      try {
        return await checkout.completeCheckout(
          request(
            key: key,
            lines: [CheckoutLineInput(productId: salt.id, quantity: 120)],
            payments: const [
              PaymentInput(method: PaymentMethod.cash, amountPaise: 336000),
            ],
          ),
        );
      } on CheckoutException catch (e) {
        return e;
      }
    }

    final results = await Future.wait([attempt('cc-1'), attempt('cc-2')]);
    final successes = results.whereType<CompletedSale>().length;
    final failures = results
        .whereType<CheckoutException>()
        .where((e) => e.code == 'insufficient_stock')
        .length;
    expect(successes, 1);
    expect(failures, 1);
    expect((await db.select(db.sales).get()).length, 1);
    expect(await db.stockBalanceMilli(salt.id), 0);
  });

  test('concurrent checkouts on two connections: exactly one wins', () async {
    // File-backed database, two independent connections in two separate
    // isolates — proves the SQLite-level serialization (counter-first
    // write lock + busy timeout), not just Drift's same-connection queue.
    // Isolates are required: in one isolate, a busy-waiting writer blocks
    // the only thread that could release the lock, so same-isolate
    // two-connection contention would deadlock until the timeout.
    final tempDir = await Directory.systemTemp.createTemp('rr_conc_');
    addTearDown(() => tempDir.delete(recursive: true));
    final file = File('${tempDir.path}/conc.db');
    final seedDb = AppDatabase.file(file);
    await seedDb.seedIfEmpty();
    final products = await seedDb.getActiveProducts();
    final saltId = products.firstWhere((p) => p.name == 'Tata Salt 1 kg').id;
    await seedDb.close();

    final results = await Future.wait([
      Isolate.run(
        () => isolatedCheckout({
          'path': file.path,
          'key': 'conc-a',
          'productId': saltId,
        }),
      ),
      Isolate.run(
        () => isolatedCheckout({
          'path': file.path,
          'key': 'conc-b',
          'productId': saltId,
        }),
      ),
    ]);
    expect(results.where((r) => r['ok'] as bool).length, 1);
    expect(
      results
          .where((r) => !(r['ok'] as bool))
          .where((r) => r['code'] == 'insufficient_stock')
          .length,
      1,
    );
    final verify = AppDatabase.file(file);
    addTearDown(verify.close);
    final sales = await verify.select(verify.sales).get();
    expect(sales.length, 1);
    expect(await verify.stockBalanceMilli(saltId), 0);
  });

  test('variant sale uses variant price and deducts parent stock', () async {
    // Create a variable product with one variant (via the catalog service
    // would be ideal; direct inserts keep this test focused on checkout).
    final store = await db.getStore();
    final productId = const Uuid().v4();
    final variantId = const Uuid().v4();
    await db
        .into(db.products)
        .insert(
          ProductsCompanion.insert(
            id: productId,
            storeId: store!.id,
            name: 'Test Variable Tea',
            sku: 'TEST-VAR-1',
            purchaseCostPaise: 10000,
            sellingPricePaise: 20000,
            mrpPaise: 22000,
            taxProfileId: Value(tea.taxProfileId),
            createdAt: DateTime.now().toUtc(),
            updatedAt: DateTime.now().toUtc(),
          ),
        );
    await db
        .into(db.productVariants)
        .insert(
          ProductVariantsCompanion.insert(
            id: variantId,
            productId: productId,
            name: '500 g pack',
            sku: 'TEST-VAR-1-500G',
            sellingPricePaise: 30000,
            createdAt: DateTime.now().toUtc(),
          ),
        );
    await db
        .into(db.stockMovements)
        .insert(
          StockMovementsCompanion.insert(
            id: const Uuid().v4(),
            storeId: store.id,
            productId: productId,
            movementType: 'opening',
            quantityDeltaMilli: 5000,
            balanceAfterMilli: 5000,
            createdAt: DateTime.now().toUtc(),
          ),
        );

    final completed = await checkout.completeCheckout(
      request(
        key: 'var-1',
        lines: [
          CheckoutLineInput(
            productId: productId,
            variantId: variantId,
            quantity: 2,
          ),
        ],
        payments: const [
          PaymentInput(method: PaymentMethod.cash, amountPaise: 60000),
        ],
      ),
    );
    // Variant price ₹300 x2 incl 5% (tea's profile): per unit taxable
    // 28571, tax 1429; totals taxable 57142, tax 2858, grand total 60000.
    expect(completed.items.first.variantId, variantId);
    expect(completed.items.first.sku, 'TEST-VAR-1-500G');
    expect(completed.items.first.unitPricePaise, 30000);
    expect(completed.sale.grandTotalPaise, 60000);
    // Parent product stock deducted (5 -> 3 units); no variant ledger.
    expect(await db.stockBalanceMilli(productId), 3000);
  });

  test('receipt model loads from the persisted sale', () async {
    final completed = await checkout.completeCheckout(
      request(
        key: 'rcpt-1',
        lines: [CheckoutLineInput(productId: salt.id, quantity: 1)],
        payments: const [
          PaymentInput(method: PaymentMethod.cash, amountPaise: 6000),
        ],
      ),
    );
    final receipt = await ReceiptModel.load(db, completed.sale.id);
    expect(receipt, isA<ReceiptModel>());
    expect(receipt!.sale.invoiceNumber, completed.sale.invoiceNumber);
    expect(receipt.items.length, 1);
    expect(receipt.changeDuePaise, 3200);
    expect(receipt.tenderedPaise, 6000);
    expect(receipt.supplyLabel, contains('Intra-state'));
    expect(await ReceiptModel.load(db, 'no-such-sale'), isA<Null>());
  });
}
