import 'package:drift/drift.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

import '../../core/checkout/cart_calculation.dart';
import '../../core/checkout/discount_calculation.dart';
import '../../core/checkout/gst_calculation.dart';
import '../../core/checkout/invoice_number.dart';
import '../../core/database/app_database.dart';

/// Atomic, idempotent checkout. See
/// docs/phase_3/PHASE_3_CHECKOUT_TRANSACTION.md for the full design.
///
/// One logical checkout = one [CheckoutRequest] with a stable
/// [CheckoutRequest.idempotencyKey]. The caller (POS page) generates one
/// key per cart and reuses it for retries of that same cart; a new cart
/// gets a new key. Re-submitting the same key returns the already-created
/// sale instead of creating a second one.
///
/// Everything inside [completeCheckout] runs in a single Drift
/// transaction: invoice allocation, sale + items + payments, stock
/// movements, audit. Any failure rolls the whole thing back — no partial
/// sale can exist. The invoice-counter row is updated FIRST inside the
/// transaction so the write lock is held before any stock or idempotency
/// read is trusted; a duplicate or failed attempt rolls the counter back
/// too, so failed transactions never consume an invoice number.
class CheckoutService {
  final AppDatabase db;

  CheckoutService(this.db);

  /// Test-only failure injection: throw a [CheckoutException] after the
  /// named step, inside the transaction, to prove rollback. Production
  /// code never sets this.
  CheckoutFailurePoint failureInjection = CheckoutFailurePoint.none;

  Future<CompletedSale> completeCheckout(CheckoutRequest request) async {
    _validateRequestShape(request);
    // Retry the whole transaction on SQLITE_BUSY / SQLITE_LOCKED.
    // The C-level busy_timeout is NOT honoured by the sqlite3 build in
    // this environment (verified by experiment: a second writer fails
    // after ~70 ms despite PRAGMA busy_timeout = 5000), so contention
    // is retried here at the Dart level. The transaction rolled back on
    // failure, and idempotency makes a retry safe even if an earlier
    // attempt actually committed (the key then returns the original sale).
    var attempt = 0;
    while (true) {
      attempt++;
      try {
        final completed = await db.transaction(() async {
          return await _completeInTransaction(request);
        });
        return completed;
      } on _DuplicateCheckout catch (e) {
        // The duplicate's transaction rolled back (counter untouched); the
        // original sale is returned instead of a second sale.
        final existing = await _loadCompleted(e.saleId);
        if (existing == null) rethrow;
        return existing;
      } on SqliteException catch (e) {
        if ((e.resultCode == 5 || e.resultCode == 6) && attempt <= 50) {
          final delayMs = 50 + (attempt - 1) * 10;
          await Future<void>.delayed(
            Duration(milliseconds: delayMs > 200 ? 200 : delayMs),
          );
          continue;
        }
        rethrow;
      }
    }
  }

  Future<CompletedSale> _completeInTransaction(CheckoutRequest request) async {
    final now = (request.at ?? DateTime.now()).toUtc();
    final store = await db.getStore();
    if (store == null) {
      throw const CheckoutException(
        'no_store',
        'No store is configured. Set up the store before checkout.',
      );
    }

    // 1. Invoice counter FIRST: takes the write lock before any read is
    // trusted (see the transaction doc). Series = configurable prefix.
    final series = await _invoiceSeries();
    final fy = financialYearFor(now);
    final sequence = await _allocateSequence(series, fy);
    final invoiceNumber = formatInvoiceNumber(
      series: series,
      financialYear: fy,
      sequence: sequence,
    );

    // 2. Idempotency: same key -> return the original sale. Throwing the
    // marker rolls this transaction back (counter increment undone) and
    // the caller loads + returns the original.
    final existing = await db.saleByIdempotencyKey(request.idempotencyKey);
    if (existing != null) {
      throw _DuplicateCheckout(existing.id);
    }

    // 3. Re-read every product/variant/tax profile from live data and
    // re-validate. Nothing from the cart UI is trusted here.
    final lines = await _buildLiveLines(request);
    final bill = calculateBill(
      lines: lines,
      billDiscount: request.billDiscount,
      supply: request.supply,
    );

    // 4. Stock validation (inside the transaction, after the counter
    // write, so balances are current): group by parent product — variant
    // stock is NOT tracked separately in Phase 3; all variants of a
    // product draw from the parent product's pool.
    final requiredByProduct = <String, int>{};
    for (final line in lines) {
      requiredByProduct[line.productId] =
          (requiredByProduct[line.productId] ?? 0) + line.quantity;
    }
    final balanceByProduct = <String, int>{};
    for (final entry in requiredByProduct.entries) {
      final balanceMilli = await db.stockBalanceMilli(entry.key);
      balanceByProduct[entry.key] = balanceMilli;
      if (entry.value * 1000 > balanceMilli) {
        final product = lines
            .firstWhere((l) => l.productId == entry.key)
            .productName;
        throw CheckoutException(
          'insufficient_stock',
          'Not enough stock for $product: ${entry.value} requested, '
              '${balanceMilli ~/ 1000} available.',
        );
      }
    }

    // 5. Payment validation against the RECOMPUTED total.
    _validatePayments(request.payments, bill.grandTotalPaise);
    final changeDue = _changeDue(request.payments, bill.grandTotalPaise);

    // 6. Persist: sale, items, payments, stock movements, audit.
    final saleId = const Uuid().v4();
    final storeStateCode = await _resolveStoreStateCode(store);
    final trimmedCustomerName = request.customerName?.trim();
    await db
        .into(db.sales)
        .insert(
          SalesCompanion.insert(
            id: saleId,
            storeId: store.id,
            invoiceNumber: invoiceNumber,
            financialYear: fy,
            invoiceSeries: series,
            customerName: Value(
              trimmedCustomerName == null || trimmedCustomerName.isEmpty
                  ? null
                  : trimmedCustomerName,
            ),
            subtotalPaise: bill.subtotalPaise,
            itemDiscountPaise: bill.itemDiscountPaise,
            billDiscountPaise: bill.billDiscountPaise,
            taxablePaise: bill.taxablePaise,
            cgstPaise: bill.cgstPaise,
            sgstPaise: bill.sgstPaise,
            igstPaise: bill.igstPaise,
            totalTaxPaise: bill.totalTaxPaise,
            roundOffPaise: BillCalculation.roundOffPaise,
            grandTotalPaise: bill.grandTotalPaise,
            paidPaise: bill.grandTotalPaise,
            idempotencyKey: request.idempotencyKey,
            supplyType: Value(
              request.supply == SupplyType.intra ? 'intra' : 'inter',
            ),
            storeStateCode: Value(storeStateCode),
            customerStateCode: Value(request.customerStateCode),
            createdAt: now,
          ),
        );
    _failIf(CheckoutFailurePoint.afterSale);

    for (final line in bill.lines) {
      final input = line.input;
      await db
          .into(db.saleItems)
          .insert(
            SaleItemsCompanion.insert(
              id: const Uuid().v4(),
              saleId: saleId,
              productId: input.productId,
              variantId: Value(input.variantId),
              productName: input.productName,
              sku: input.sku,
              quantityMilli: input.quantity * 1000,
              unitPricePaise: input.unitPricePaise,
              discountPaise: line.itemDiscountPaise + line.billDiscountPaise,
              taxablePaise: line.taxablePaise,
              rateBps: input.tax.rateBps,
              taxProfileId: Value(input.tax.profileId),
              hsn: Value(input.hsn),
              cgstPaise: line.cgstPaise,
              sgstPaise: line.sgstPaise,
              igstPaise: line.igstPaise,
              lineTotalPaise: line.lineTotalPaise,
            ),
          );
    }
    _failIf(CheckoutFailurePoint.afterItems);

    for (final payment in request.payments) {
      final trimmedReference = payment.reference?.trim();
      await db
          .into(db.payments)
          .insert(
            PaymentsCompanion.insert(
              id: const Uuid().v4(),
              saleId: saleId,
              method: payment.method.name,
              amountPaise: payment.amountPaise,
              reference: Value(
                trimmedReference == null || trimmedReference.isEmpty
                    ? null
                    : trimmedReference,
              ),
              createdAt: now,
            ),
          );
    }
    _failIf(CheckoutFailurePoint.afterPayments);

    for (final entry in requiredByProduct.entries) {
      final balanceMilli = balanceByProduct[entry.key]!;
      await db
          .into(db.stockMovements)
          .insert(
            StockMovementsCompanion.insert(
              id: const Uuid().v4(),
              storeId: store.id,
              productId: entry.key,
              movementType: 'sale',
              quantityDeltaMilli: -(entry.value * 1000),
              balanceAfterMilli: balanceMilli - entry.value * 1000,
              referenceType: const Value('sale'),
              referenceId: Value(saleId),
              note: Value('Sale $invoiceNumber'),
              createdAt: now,
            ),
          );
    }
    _failIf(CheckoutFailurePoint.afterStock);

    await db.recordAudit(
      action: 'sale_completed',
      entityType: 'sale',
      entityId: saleId,
      detailsJson:
          '{"invoice": "$invoiceNumber", "total_paise": '
          '${bill.grandTotalPaise}, "items": ${bill.lines.length}, '
          '"methods": [${request.payments.map((p) => '"${p.method.name}"').join(', ')}]}',
    );

    final sale = (await db.saleByIdempotencyKey(request.idempotencyKey))!;
    final items = await db.saleItemsForSale(saleId);
    final payments = await db.paymentsForSale(saleId);
    return CompletedSale(
      sale: sale,
      items: items,
      payments: payments,
      changeDuePaise: changeDue,
    );
  }

  Future<CompletedSale?> _loadCompleted(String saleId) async {
    final rows = await (db.select(
      db.sales,
    )..where((s) => s.id.equals(saleId))).getSingleOrNull();
    if (rows == null) return null;
    final items = await db.saleItemsForSale(saleId);
    final payments = await db.paymentsForSale(saleId);
    return CompletedSale(
      sale: rows,
      items: items,
      payments: payments,
      changeDuePaise: _changeDue(
        payments
            .map(
              (p) => PaymentInput(
                method: PaymentMethod.values.byName(p.method),
                amountPaise: p.amountPaise,
              ),
            )
            .toList(),
        rows.grandTotalPaise,
      ),
    );
  }

  // -- validation ------------------------------------------------------------

  void _validateRequestShape(CheckoutRequest request) {
    if (request.idempotencyKey.trim().isEmpty) {
      throw const CheckoutException(
        'invalid_request',
        'Checkout is missing its idempotency key.',
      );
    }
    if (request.lines.isEmpty) {
      throw const CheckoutException(
        'empty_cart',
        'The cart is empty — add a product before checkout.',
      );
    }
    for (final line in request.lines) {
      if (line.quantity <= 0) {
        throw const CheckoutException(
          'invalid_quantity',
          'Quantity must be at least 1.',
        );
      }
      if (line.itemDiscount.type == DiscountType.fixedPaise &&
          line.itemDiscount.value < 0) {
        throw const CheckoutException(
          'invalid_discount',
          'Discounts cannot be negative.',
        );
      }
      if (line.itemDiscount.type == DiscountType.percentBps &&
          (line.itemDiscount.value < 0 || line.itemDiscount.value > 10000)) {
        throw const CheckoutException(
          'invalid_discount',
          'Percentage discount must be between 0% and 100%.',
        );
      }
    }
    if (request.billDiscount.type == DiscountType.fixedPaise &&
        request.billDiscount.value < 0) {
      throw const CheckoutException(
        'invalid_discount',
        'Discounts cannot be negative.',
      );
    }
    if (request.billDiscount.type == DiscountType.percentBps &&
        (request.billDiscount.value < 0 ||
            request.billDiscount.value > 10000)) {
      throw const CheckoutException(
        'invalid_discount',
        'Percentage discount must be between 0% and 100%.',
      );
    }
    if (request.supply == SupplyType.inter) {
      if (!isValidStateCode(request.customerStateCode)) {
        throw const CheckoutException(
          'missing_customer_state',
          'An inter-state (IGST) sale needs the customer state code '
              '(2 digits, e.g. 29 for Karnataka).',
        );
      }
    }
    if (request.payments.isEmpty) {
      throw const CheckoutException(
        'no_payment',
        'Add at least one payment before completing the sale.',
      );
    }
    for (final payment in request.payments) {
      if (payment.amountPaise <= 0) {
        throw const CheckoutException(
          'invalid_payment',
          'Payment amounts must be greater than zero.',
        );
      }
    }
  }

  void _validatePayments(List<PaymentInput> payments, int grandTotal) {
    final cash = payments
        .where((p) => p.method == PaymentMethod.cash)
        .fold<int>(0, (a, p) => a + p.amountPaise);
    final nonCash = payments
        .where((p) => p.method != PaymentMethod.cash)
        .fold<int>(0, (a, p) => a + p.amountPaise);
    // UPI/card must never exceed the bill: only cash can over-tender
    // (the excess is returned as change).
    if (nonCash > grandTotal) {
      throw const CheckoutException(
        'invalid_payment',
        'UPI/card payments exceed the bill total.',
      );
    }
    if (cash < grandTotal - nonCash) {
      final tendered = cash + nonCash;
      throw CheckoutException(
        'payment_mismatch',
        'Payments total ₹${(tendered / 100).toStringAsFixed(2)} but the bill '
            'is ₹${(grandTotal / 100).toStringAsFixed(2)}. Please review the '
            'bill and the payments.',
      );
    }
  }

  /// Cash tendered above the amount due from cash. Zero when cash covers
  /// exactly the cash share (or when no cash was tendered).
  int _changeDue(List<PaymentInput> payments, int grandTotal) {
    final cash = payments
        .where((p) => p.method == PaymentMethod.cash)
        .fold<int>(0, (a, p) => a + p.amountPaise);
    final nonCash = payments
        .where((p) => p.method != PaymentMethod.cash)
        .fold<int>(0, (a, p) => a + p.amountPaise);
    final dueFromCash = grandTotal - nonCash;
    final change = cash - dueFromCash;
    return change > 0 ? change : 0;
  }

  // -- live data -------------------------------------------------------------

  /// Re-read products/variants/tax profiles and build priced cart lines
  /// from CURRENT database values. Throws [CheckoutException] when a
  /// product is missing, archived, or its tax profile is gone.
  Future<List<CartLineInput>> _buildLiveLines(CheckoutRequest request) async {
    final lines = <CartLineInput>[];
    for (final requested in request.lines) {
      final productRows = await (db.select(
        db.products,
      )..where((p) => p.id.equals(requested.productId))).getSingleOrNull();
      if (productRows == null) {
        throw const CheckoutException(
          'product_missing',
          'A product in the cart no longer exists.',
        );
      }
      if (!productRows.isActive) {
        throw CheckoutException(
          'product_archived',
          '${productRows.name} is archived and cannot be sold.',
        );
      }

      var unitPrice = productRows.sellingPricePaise;
      String? variantId;
      String displayName = productRows.name;
      String displaySku = productRows.sku;
      if (requested.variantId != null) {
        final variantRows = await (db.select(
          db.productVariants,
        )..where((v) => v.id.equals(requested.variantId!))).getSingleOrNull();
        if (variantRows == null || variantRows.productId != productRows.id) {
          throw const CheckoutException(
            'variant_missing',
            'A variant in the cart no longer exists.',
          );
        }
        if (!variantRows.isActive) {
          throw CheckoutException(
            'variant_archived',
            '${variantRows.name} is archived and cannot be sold.',
          );
        }
        unitPrice = variantRows.sellingPricePaise;
        variantId = variantRows.id;
        displayName = '${productRows.name} — ${variantRows.name}';
        displaySku = variantRows.sku;
      }

      TaxSnapshot tax;
      if (productRows.taxProfileId == null) {
        tax = TaxSnapshot.zero;
      } else {
        final profileRows =
            await (db.select(db.taxProfiles)
                  ..where((t) => t.id.equals(productRows.taxProfileId!)))
                .getSingleOrNull();
        if (profileRows == null || !profileRows.isActive) {
          throw CheckoutException(
            'tax_profile_missing',
            'The tax profile for ${productRows.name} is missing or '
                'inactive. Fix the product before selling it.',
          );
        }
        tax = TaxSnapshot(
          profileId: profileRows.id,
          profileName: profileRows.name,
          rateBps: profileRows.rateBps,
          cgstBps: profileRows.cgstBps,
          sgstBps: profileRows.sgstBps,
          igstBps: profileRows.igstBps,
          isInclusive: profileRows.isInclusive,
        );
      }

      lines.add(
        CartLineInput(
          productId: productRows.id,
          variantId: variantId,
          productName: displayName,
          sku: displaySku,
          hsn: productRows.hsn,
          unitPricePaise: unitPrice,
          quantity: requested.quantity,
          tax: tax,
          itemDiscount: requested.itemDiscount,
        ),
      );
    }
    return lines;
  }

  // -- invoice numbering -----------------------------------------------------

  Future<String> _invoiceSeries() async {
    final configured = (await db.getSetting('invoice_prefix'))?.trim();
    if (configured == null || configured.isEmpty) return 'RVT';
    final series = configured.toUpperCase();
    if (series.contains('/') || series.contains(' ')) {
      throw const CheckoutException(
        'invalid_invoice_series',
        'The invoice prefix must not contain spaces or slashes.',
      );
    }
    return series;
  }

  /// Allocate the next sequence for (series, financialYear), atomically.
  /// INSERT-if-absent (conflict target is the (series, financialYear)
  /// unique key — NOT the row id) + a single UPDATE that increments from
  /// the committed value, then read the new value back.
  Future<int> _allocateSequence(String series, String fy) async {
    await db
        .into(db.invoiceCounters)
        .insert(
          InvoiceCountersCompanion.insert(
            id: const Uuid().v4(),
            series: series,
            financialYear: fy,
          ),
          onConflict: DoNothing(
            target: [
              db.invoiceCounters.series,
              db.invoiceCounters.financialYear,
            ],
          ),
        );
    await db.customStatement(
      'UPDATE invoice_counters SET last_sequence = last_sequence + 1 '
      'WHERE series = ? AND financial_year = ?',
      [series, fy],
    );
    final row =
        await (db.select(db.invoiceCounters)..where(
              (c) => c.series.equals(series) & c.financialYear.equals(fy),
            ))
            .getSingle();
    return row.lastSequence;
  }

  Future<String?> _resolveStoreStateCode(Store store) async {
    final configured = await db.getSetting('store_state_code');
    if (isValidStateCode(configured)) return configured;
    return stateCodeFromGstin(store.gstin);
  }

  void _failIf(CheckoutFailurePoint point) {
    if (failureInjection == point) {
      throw CheckoutException(
        'injected_failure',
        'Simulated failure after $point (test hook).',
      );
    }
  }
}

/// One line the cashier wants to sell. Prices and tax come from the live
/// database at checkout time — the caller supplies identity + quantity +
/// item discount only.
class CheckoutLineInput {
  final String productId;
  final String? variantId;
  final int quantity;
  final Discount itemDiscount;

  const CheckoutLineInput({
    required this.productId,
    this.variantId,
    required this.quantity,
    this.itemDiscount = const Discount.none(),
  });
}

enum PaymentMethod { cash, upi, card }

/// One tender: method + amount. UPI/card references are optional and are
/// never card numbers, CVVs or PINs.
class PaymentInput {
  final PaymentMethod method;
  final int amountPaise;
  final String? reference;

  const PaymentInput({
    required this.method,
    required this.amountPaise,
    this.reference,
  });
}

class CheckoutRequest {
  final String idempotencyKey;
  final List<CheckoutLineInput> lines;
  final Discount billDiscount;
  final SupplyType supply;
  final String? customerName;
  final String? customerStateCode;
  final List<PaymentInput> payments;

  /// Sale timestamp override (tests pin the date for invoice FY and
  /// dashboard boundaries). Defaults to now.
  final DateTime? at;

  const CheckoutRequest({
    required this.idempotencyKey,
    required this.lines,
    this.billDiscount = const Discount.none(),
    this.supply = SupplyType.intra,
    this.customerName,
    this.customerStateCode,
    required this.payments,
    this.at,
  });
}

/// A persisted sale with its items, payments and cash change due.
class CompletedSale {
  final Sale sale;
  final List<SaleItem> items;
  final List<Payment> payments;
  final int changeDuePaise;

  const CompletedSale({
    required this.sale,
    required this.items,
    required this.payments,
    required this.changeDuePaise,
  });
}

/// User-safe checkout failure. [code] is machine-readable, [message] is
/// shown to the cashier as-is.
class CheckoutException implements Exception {
  final String code;
  final String message;

  const CheckoutException(this.code, this.message);

  @override
  String toString() => 'CheckoutException($code): $message';
}

/// Internal marker: the idempotency key already has a sale. Thrown inside
/// the transaction so the counter increment rolls back; the caller then
/// loads and returns the original sale.
class _DuplicateCheckout {
  final String saleId;

  const _DuplicateCheckout(this.saleId);
}

/// Test-only failure injection points inside the checkout transaction.
enum CheckoutFailurePoint {
  none,
  afterSale,
  afterItems,
  afterPayments,
  afterStock,
}
