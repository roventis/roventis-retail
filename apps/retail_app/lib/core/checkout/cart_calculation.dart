/// Cart / bill calculation — pure integer-paise arithmetic.
///
/// One pass per line:
/// 1. gross = unit price x quantity (the listed selling price, inclusive
///    or exclusive per the line's tax profile).
/// 2. Item discount -> net.
/// 3. Bill discount (allocated proportionally across lines) -> net after
///    bill discount.
/// 4. Tax from the adjusted net: inclusive profiles extract the tax,
///    exclusive profiles add it. The tax is split CGST/SGST or IGST.
/// 5. Line total = taxable + tax.
///
/// The bill total is the exact sum of line totals; round-off is always 0
/// (Phase 3 policy — no bill-level rupee rounding).
library;

import 'discount_calculation.dart';
import 'gst_calculation.dart';

/// One cart line as priced at checkout time. The service builds these
/// from live product + tax-profile rows (re-read inside the checkout
/// transaction), so a price or profile edit between "add to cart" and
/// "charge" is caught by the recalculation.
class CartLineInput {
  final String productId;
  final String? variantId;
  final String productName;
  final String sku;
  final String? hsn;
  final int unitPricePaise;
  final int quantity;
  final TaxSnapshot tax;
  final Discount itemDiscount;

  const CartLineInput({
    required this.productId,
    required this.variantId,
    required this.productName,
    required this.sku,
    required this.hsn,
    required this.unitPricePaise,
    required this.quantity,
    required this.tax,
    this.itemDiscount = const Discount.none(),
  });
}

/// The fully calculated result for one line. Every value is a snapshot
/// that is persisted on the sale item.
class LineCalculation {
  final CartLineInput input;
  final int grossPaise;
  final int itemDiscountPaise;
  final int billDiscountPaise;
  final int taxablePaise;
  final int cgstPaise;
  final int sgstPaise;
  final int igstPaise;
  final int lineTotalPaise;

  const LineCalculation({
    required this.input,
    required this.grossPaise,
    required this.itemDiscountPaise,
    required this.billDiscountPaise,
    required this.taxablePaise,
    required this.cgstPaise,
    required this.sgstPaise,
    required this.igstPaise,
    required this.lineTotalPaise,
  });

  int get taxPaise => cgstPaise + sgstPaise + igstPaise;

  /// Net amount after both discounts (== line total for inclusive lines).
  int get netPaise => grossPaise - itemDiscountPaise - billDiscountPaise;
}

/// The fully calculated result for a whole bill.
class BillCalculation {
  final List<LineCalculation> lines;
  final int subtotalPaise;
  final int itemDiscountPaise;
  final int billDiscountPaise;
  final int taxablePaise;
  final int cgstPaise;
  final int sgstPaise;
  final int igstPaise;
  final int totalTaxPaise;

  /// Phase 3 policy: always 0 — the grand total is the exact sum of
  /// rounded line totals; no bill-level rounding is applied.
  static const int roundOffPaise = 0;

  final int grandTotalPaise;

  const BillCalculation({
    required this.lines,
    required this.subtotalPaise,
    required this.itemDiscountPaise,
    required this.billDiscountPaise,
    required this.taxablePaise,
    required this.cgstPaise,
    required this.sgstPaise,
    required this.igstPaise,
    required this.totalTaxPaise,
    required this.grandTotalPaise,
  });

  int get itemCount => lines.fold<int>(0, (a, l) => a + l.input.quantity);
}

/// Calculate a whole bill from its lines, a bill-level discount and the
/// supply type. Throws [ArgumentError] on invalid input (negative price,
/// non-positive quantity, out-of-range rate).
BillCalculation calculateBill({
  required List<CartLineInput> lines,
  required Discount billDiscount,
  required SupplyType supply,
}) {
  if (lines.isEmpty) {
    throw ArgumentError('cannot calculate an empty bill');
  }
  for (final line in lines) {
    if (line.unitPricePaise < 0) {
      throw ArgumentError('negative unit price: ${line.unitPricePaise}');
    }
    if (line.quantity <= 0) {
      throw ArgumentError('quantity must be positive: ${line.quantity}');
    }
  }

  // Pass 1: gross + item discount per line.
  final grosses = <int>[];
  final itemDiscounts = <int>[];
  final nets = <int>[];
  for (final line in lines) {
    final gross = line.unitPricePaise * line.quantity;
    final itemDisc = line.itemDiscount.amountOn(gross);
    grosses.add(gross);
    itemDiscounts.add(itemDisc);
    nets.add(gross - itemDisc);
  }

  // Pass 2: bill discount amount, allocated across post-item-discount nets.
  final totalNet = nets.fold<int>(0, (a, b) => a + b);
  final billAmount = billDiscount.amountOn(totalNet);
  final allocations = allocateProportionally(billAmount, nets);

  // Pass 3: taxable + tax per line from the adjusted net.
  final calculated = <LineCalculation>[];
  var subtotal = 0;
  var itemDiscountTotal = 0;
  var taxableTotal = 0;
  var cgstTotal = 0;
  var sgstTotal = 0;
  var igstTotal = 0;
  var grandTotal = 0;
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final netAfterBill = nets[i] - allocations[i];
    final int taxable;
    final int tax;
    if (line.tax.isInclusive) {
      tax = inclusiveTaxPortion(netAfterBill, line.tax.rateBps);
      taxable = netAfterBill - tax;
    } else {
      taxable = netAfterBill;
      tax = exclusiveTax(taxable, line.tax.rateBps);
    }
    final split = splitTax(
      taxPaise: tax,
      supply: supply,
      rateBps: line.tax.rateBps,
      cgstBps: line.tax.cgstBps,
      sgstBps: line.tax.sgstBps,
    );
    final lineTotal = taxable + tax;
    calculated.add(
      LineCalculation(
        input: line,
        grossPaise: grosses[i],
        itemDiscountPaise: itemDiscounts[i],
        billDiscountPaise: allocations[i],
        taxablePaise: taxable,
        cgstPaise: split.cgstPaise,
        sgstPaise: split.sgstPaise,
        igstPaise: split.igstPaise,
        lineTotalPaise: lineTotal,
      ),
    );
    subtotal += grosses[i];
    itemDiscountTotal += itemDiscounts[i];
    taxableTotal += taxable;
    cgstTotal += split.cgstPaise;
    sgstTotal += split.sgstPaise;
    igstTotal += split.igstPaise;
    grandTotal += lineTotal;
  }

  return BillCalculation(
    lines: calculated,
    subtotalPaise: subtotal,
    itemDiscountPaise: itemDiscountTotal,
    billDiscountPaise: billAmount,
    taxablePaise: taxableTotal,
    cgstPaise: cgstTotal,
    sgstPaise: sgstTotal,
    igstPaise: igstTotal,
    totalTaxPaise: cgstTotal + sgstTotal + igstTotal,
    grandTotalPaise: grandTotal,
  );
}
