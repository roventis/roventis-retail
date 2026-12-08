import 'package:flutter_test/flutter_test.dart';
import 'package:roventis_retail/core/checkout/cart_calculation.dart';
import 'package:roventis_retail/core/checkout/discount_calculation.dart';
import 'package:roventis_retail/core/checkout/gst_calculation.dart';
import 'package:roventis_retail/core/checkout/invoice_number.dart';

/// Expected values are hand-computed (see comments) — these tests pin the
/// GST engine against independent arithmetic, not against itself.
void main() {
  group('inclusive tax extraction', () {
    test('18% on ₹118 gives taxable ₹100 + tax ₹18', () {
      expect(inclusiveTaxPortion(11800, 1800), 1800);
      expect(11800 - inclusiveTaxPortion(11800, 1800), 10000);
    });
    test('5% on ₹105 gives taxable ₹100 + tax ₹5', () {
      expect(inclusiveTaxPortion(10500, 500), 500);
    });
    test('12% on ₹112 gives taxable ₹100 + tax ₹12', () {
      expect(inclusiveTaxPortion(11200, 1200), 1200);
    });
    test('28% on ₹128 gives taxable ₹100 + tax ₹28', () {
      expect(inclusiveTaxPortion(12800, 2800), 2800);
    });
    test('0% gives zero tax', () {
      expect(inclusiveTaxPortion(9999, 0), 0);
    });
    test('₹100 at 5% inclusive rounds: taxable ₹95.24, tax ₹4.76', () {
      // net = round(10000 * 10000 / 10500) = round(9523.81) = 9524.
      expect(inclusiveTaxPortion(10000, 500), 476);
    });
    test('negative amount throws', () {
      expect(() => inclusiveTaxPortion(-1, 1800), throwsArgumentError);
    });
    test('rate out of range throws', () {
      expect(() => inclusiveTaxPortion(100, 10001), throwsArgumentError);
    });
  });

  group('exclusive tax', () {
    test('all standard rates on ₹100', () {
      expect(exclusiveTax(10000, 0), 0);
      expect(exclusiveTax(10000, 500), 500);
      expect(exclusiveTax(10000, 1200), 1200);
      expect(exclusiveTax(10000, 1800), 1800);
      expect(exclusiveTax(10000, 2800), 2800);
    });
    test('paise rounding: ₹3.33 at 18% -> ₹0.60 (59.94 rounds up)', () {
      // 333 * 1800 / 10000 = 59.94 -> 60.
      expect(exclusiveTax(333, 1800), 60);
    });
    test('paise rounding down: ₹3.31 at 18% -> ₹0.60 (59.58 rounds up)', () {
      expect(exclusiveTax(331, 1800), 60);
    });
    test('half-up boundary: taxable 250 at 5% -> 12.5 rounds to 13', () {
      // 250 * 500 / 10000 = 12.5 -> 13.
      expect(exclusiveTax(250, 500), 13);
    });
  });

  group('tax split', () {
    test('intra-state splits tax, components sum exactly', () {
      final split = splitTax(
        taxPaise: 1525,
        supply: SupplyType.intra,
        rateBps: 1800,
        cgstBps: 900,
        sgstBps: 900,
      );
      // CGST = round(1525 * 900 / 1800) = round(762.5) = 763; SGST = 762.
      expect(split.cgstPaise, 763);
      expect(split.sgstPaise, 762);
      expect(split.igstPaise, 0);
      expect(split.totalPaise, 1525);
    });
    test('odd tax of ₹0.05 splits 3/2', () {
      final split = splitTax(
        taxPaise: 5,
        supply: SupplyType.intra,
        rateBps: 500,
        cgstBps: 250,
        sgstBps: 250,
      );
      expect(split.cgstPaise, 3);
      expect(split.sgstPaise, 2);
    });
    test('inter-state puts everything in IGST', () {
      final split = splitTax(
        taxPaise: 1800,
        supply: SupplyType.inter,
        rateBps: 1800,
        cgstBps: 900,
        sgstBps: 900,
      );
      expect(split.cgstPaise, 0);
      expect(split.sgstPaise, 0);
      expect(split.igstPaise, 1800);
    });
    test('zero tax splits to zero', () {
      final split = splitTax(
        taxPaise: 0,
        supply: SupplyType.intra,
        rateBps: 1800,
        cgstBps: 900,
        sgstBps: 900,
      );
      expect(split.totalPaise, 0);
    });
  });

  group('discounts', () {
    test('fixed item discount', () {
      expect(const Discount.fixed(2500).amountOn(10000), 2500);
    });
    test('percent item discount: 10% of ₹100', () {
      expect(const Discount.percent(1000).amountOn(10000), 1000);
    });
    test('discount is clamped to the base', () {
      expect(const Discount.fixed(99999).amountOn(5000), 5000);
      expect(const Discount.percent(15000).amountOn(5000), 5000);
    });
    test('negative discount clamps to zero', () {
      expect(const Discount.fixed(-100).amountOn(5000), 0);
    });
    test('none discount is zero', () {
      expect(const Discount.none().amountOn(5000), 0);
    });
  });

  group('bill discount allocation', () {
    test('exact split with no remainder', () {
      expect(allocateProportionally(1000, [10000, 5000, 5000]), [
        500,
        250,
        250,
      ]);
    });
    test('leftover paise go to the largest remainder, ties by line order', () {
      // 10 across [100, 100, 100]: floor 3 each, 1 leftover, all
      // remainders equal (100) -> first line gets it.
      final alloc = allocateProportionally(10, [100, 100, 100]);
      expect(alloc, [4, 3, 3]);
      expect(alloc.reduce((a, b) => a + b), 10);
    });
    test('allocations always sum exactly, even with awkward bases', () {
      final alloc = allocateProportionally(999, [333, 777, 1]);
      expect(alloc.reduce((a, b) => a + b), 999);
      // 999*333/1111 = 299.4 -> 299; 999*777/1111 = 698.5 -> 698;
      // 999*1/1111 = 0.89 -> 0; leftover 2 -> lines with largest
      // remainders (777-line .5, 1-line .89) get +1 each.
      expect(alloc, [299, 699, 1]);
    });
    test('discount larger than the base clamps to the base', () {
      expect(allocateProportionally(9999, [100, 200]), [100, 200]);
    });
    test('zero base allocates nothing', () {
      expect(allocateProportionally(100, [0, 0]), [0, 0]);
    });
  });

  TaxSnapshot profile(int rateBps, {bool inclusive = true}) => TaxSnapshot(
    profileId: 'tax-$rateBps',
    profileName: 'GST $rateBps',
    rateBps: rateBps,
    cgstBps: rateBps ~/ 2,
    sgstBps: rateBps - rateBps ~/ 2,
    igstBps: rateBps,
    isInclusive: inclusive,
  );

  CartLineInput line(
    String name,
    int unitPrice, {
    int qty = 1,
    int rateBps = 1800,
    bool inclusive = true,
    Discount discount = const Discount.none(),
  }) => CartLineInput(
    productId: 'p-$name',
    variantId: null,
    productName: name,
    sku: 'SKU-$name',
    hsn: '1006',
    unitPricePaise: unitPrice,
    quantity: qty,
    tax: profile(rateBps, inclusive: inclusive),
    itemDiscount: discount,
  );

  group('bill calculation', () {
    test('inclusive multi-rate cart', () {
      // 2 x ₹118 @18% incl + 1 x ₹105 @5% incl.
      final bill = calculateBill(
        lines: [line('a', 11800, qty: 2), line('b', 10500, rateBps: 500)],
        billDiscount: const Discount.none(),
        supply: SupplyType.intra,
      );
      expect(bill.subtotalPaise, 34100);
      expect(bill.taxablePaise, 30000);
      expect(bill.cgstPaise, 2050); // 1800 + 250
      expect(bill.sgstPaise, 2050);
      expect(bill.totalTaxPaise, 4100);
      expect(bill.grandTotalPaise, 34100);
      expect(BillCalculation.roundOffPaise, 0);
    });
    test('exclusive cart: ₹100 x2 @18% -> total ₹236', () {
      final bill = calculateBill(
        lines: [line('a', 10000, qty: 2, inclusive: false)],
        billDiscount: const Discount.none(),
        supply: SupplyType.intra,
      );
      expect(bill.taxablePaise, 20000);
      expect(bill.totalTaxPaise, 3600);
      expect(bill.grandTotalPaise, 23600);
    });
    test('inter-state cart puts all tax in IGST', () {
      final bill = calculateBill(
        lines: [line('a', 10000, inclusive: false)],
        billDiscount: const Discount.none(),
        supply: SupplyType.inter,
      );
      expect(bill.igstPaise, 1800);
      expect(bill.cgstPaise, 0);
      expect(bill.sgstPaise, 0);
      expect(bill.grandTotalPaise, 11800);
    });
    test('0% GST line is tax-free', () {
      final bill = calculateBill(
        lines: [line('a', 5000, rateBps: 0)],
        billDiscount: const Discount.none(),
        supply: SupplyType.intra,
      );
      expect(bill.totalTaxPaise, 0);
      expect(bill.taxablePaise, 5000);
      expect(bill.grandTotalPaise, 5000);
    });
    test('item discount reduces the taxable base (exclusive)', () {
      // ₹1000 @18% excl, ₹100 fixed discount -> taxable ₹900, tax ₹162.
      final bill = calculateBill(
        lines: [
          line(
            'a',
            100000,
            inclusive: false,
            discount: const Discount.fixed(10000),
          ),
        ],
        billDiscount: const Discount.none(),
        supply: SupplyType.intra,
      );
      expect(bill.itemDiscountPaise, 10000);
      expect(bill.taxablePaise, 90000);
      expect(bill.totalTaxPaise, 16200);
      expect(bill.grandTotalPaise, 106200);
    });
    test('item percent discount on inclusive line', () {
      // ₹1180 @18% incl, 10% off -> net ₹1062, tax = 1062 - round(1062*10000/11800)
      // = 1062 - 900 = 162, taxable 900.
      final bill = calculateBill(
        lines: [line('a', 118000, discount: const Discount.percent(1000))],
        billDiscount: const Discount.none(),
        supply: SupplyType.intra,
      );
      expect(bill.itemDiscountPaise, 11800);
      expect(bill.taxablePaise, 90000);
      expect(bill.totalTaxPaise, 16200);
      expect(bill.grandTotalPaise, 106200);
    });
    test('bill discount allocates across lines and sums exactly', () {
      // Lines (exclusive): ₹1000 @18% x1, ₹500 @5% x1. Bill discount ₹100.
      // Nets 100000, 50000 -> allocations 6667, 3333 (10000*100000/150000
      // = 6666.67 -> 6666 + largest remainder; 10000*50000/150000 = 3333.33
      // -> 3333; leftover 1 -> first line).
      final bill = calculateBill(
        lines: [
          line('a', 100000, inclusive: false),
          line('b', 50000, rateBps: 500, inclusive: false),
        ],
        billDiscount: const Discount.fixed(10000),
        supply: SupplyType.intra,
      );
      expect(bill.billDiscountPaise, 10000);
      expect(
        bill.lines.map((l) => l.billDiscountPaise).reduce((a, b) => a + b),
        10000,
      );
      expect(bill.lines[0].billDiscountPaise, 6667);
      expect(bill.lines[1].billDiscountPaise, 3333);
      // Taxable: 93333 + 46667 = 140000; tax: 16800 + 2333 = 19133.
      expect(bill.taxablePaise, 140000);
      expect(bill.totalTaxPaise, 19133);
      expect(bill.grandTotalPaise, 159133);
    });
    test('bill percent discount', () {
      final bill = calculateBill(
        lines: [line('a', 100000, inclusive: false)],
        billDiscount: const Discount.percent(1000), // 10%
        supply: SupplyType.intra,
      );
      expect(bill.billDiscountPaise, 10000);
      expect(bill.taxablePaise, 90000);
      expect(bill.totalTaxPaise, 16200);
    });
    test('mixed item + bill discounts', () {
      final bill = calculateBill(
        lines: [
          line(
            'a',
            100000,
            inclusive: false,
            discount: const Discount.fixed(5000),
          ),
          line('b', 50000, rateBps: 500, inclusive: false),
        ],
        billDiscount: const Discount.percent(1000),
        supply: SupplyType.intra,
      );
      // Item discount 5000; nets 95000 + 50000 = 145000; bill 10% = 14500.
      expect(bill.itemDiscountPaise, 5000);
      expect(bill.billDiscountPaise, 14500);
      expect(
        bill.lines.map((l) => l.billDiscountPaise).reduce((a, b) => a + b),
        14500,
      );
    });
    test('zero-value edge cases', () {
      final bill = calculateBill(
        lines: [line('free', 0, rateBps: 1800)],
        billDiscount: const Discount.none(),
        supply: SupplyType.intra,
      );
      expect(bill.grandTotalPaise, 0);
      expect(bill.totalTaxPaise, 0);
    });
    test('empty bill throws', () {
      expect(
        () => calculateBill(
          lines: [],
          billDiscount: const Discount.none(),
          supply: SupplyType.intra,
        ),
        throwsArgumentError,
      );
    });
    test('negative price and zero quantity throw', () {
      expect(
        () => calculateBill(
          lines: [line('bad', -100)],
          billDiscount: const Discount.none(),
          supply: SupplyType.intra,
        ),
        throwsArgumentError,
      );
      expect(
        () => calculateBill(
          lines: [line('bad', 100, qty: 0)],
          billDiscount: const Discount.none(),
          supply: SupplyType.intra,
        ),
        throwsArgumentError,
      );
    });
  });

  group('invoice numbers', () {
    test('financial year boundaries', () {
      expect(financialYearFor(DateTime(2026, 3, 31)), '2025-26');
      expect(financialYearFor(DateTime(2026, 4, 1)), '2026-27');
      expect(financialYearFor(DateTime(2026, 12, 8)), '2026-27');
      expect(financialYearFor(DateTime(2027, 3, 31)), '2026-27');
      expect(financialYearFor(DateTime(2027, 4, 1)), '2027-28');
    });
    test('format pads the sequence to 6 digits', () {
      expect(
        formatInvoiceNumber(
          series: 'RVT',
          financialYear: '2026-27',
          sequence: 1,
        ),
        'RVT/2026-27/000001',
      );
      expect(
        formatInvoiceNumber(
          series: 'RVT',
          financialYear: '2026-27',
          sequence: 123456,
        ),
        'RVT/2026-27/123456',
      );
    });
    test('state code from GSTIN', () {
      expect(stateCodeFromGstin('29ABCDE1234F1Z5'), '29');
      expect(stateCodeFromGstin(null), isNull);
      expect(stateCodeFromGstin(''), isNull);
      expect(stateCodeFromGstin('AB123'), isNull);
    });
    test('state code validity', () {
      expect(isValidStateCode('29'), isTrue);
      expect(isValidStateCode('01'), isTrue);
      expect(isValidStateCode('38'), isTrue);
      expect(isValidStateCode('39'), isFalse);
      expect(isValidStateCode('00'), isFalse);
      expect(isValidStateCode('2'), isFalse);
      expect(isValidStateCode(null), isFalse);
    });
  });
}
