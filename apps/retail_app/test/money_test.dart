import 'package:flutter_test/flutter_test.dart';
import 'package:roventis_retail/core/money/money.dart';

void main() {
  group('Money — integer paise, never double', () {
    test('addition and multiplication are exact', () {
      expect(const Money(19999) + const Money(1), const Money(20000));
      expect(const Money(2500) * 3, const Money(7500));
      expect(const Money(100) - const Money(250), const Money(-150));
    });

    test('percent rounds half-up (18% of ₹99.99)', () {
      // 9999 * 1800 / 10000 = 1799.82 -> 1800 paise
      expect(const Money(9999).percent(1800), const Money(1800));
    });

    test('percent of zero is zero; 5% of ₹100 is ₹5', () {
      expect(const Money(0).percent(1800), const Money(0));
      expect(const Money(10000).percent(500), const Money(500));
    });

    test('inclusive tax portion: ₹118 at 18% contains ₹18 tax', () {
      expect(const Money(11800).inclusiveTaxPortion(1800), const Money(1800));
    });

    test('inclusive tax portion is zero at 0% rate', () {
      expect(const Money(5000).inclusiveTaxPortion(0), const Money(0));
    });

    test('formats in Indian numbering with ₹', () {
      expect(const Money(123456).format(), '₹1,234.56');
      expect(const Money(100).format(), '₹1.00');
      expect(const Money(0).format(), '₹0.00');
    });

    test('negative amounts keep their sign', () {
      expect(const Money(-2150).format(), '-₹21.50');
      expect(const Money(-100).percent(1800), const Money(-18));
    });
  });
}
