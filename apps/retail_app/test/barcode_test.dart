import 'package:flutter_test/flutter_test.dart';
import 'package:roventis_retail/core/barcode/barcode.dart';
import 'package:roventis_retail/core/catalog/sku.dart';
import 'package:roventis_retail/core/catalog/validation.dart';

void main() {
  group('Barcode format detection', () {
    test('EAN-13 demo barcodes detect as ean13', () {
      expect(detectBarcodeFormat('8901030895008'), BarcodeFormat.ean13);
    });
    test('8 digits detect as ean8, 12 as upca, 6 as upce', () {
      expect(detectBarcodeFormat('12345670'), BarcodeFormat.ean8);
      expect(detectBarcodeFormat('123456789012'), BarcodeFormat.upca);
      expect(detectBarcodeFormat('123456'), BarcodeFormat.upce);
    });
    test('RRT- prefix detects as internal', () {
      expect(detectBarcodeFormat('RRT-GROC-000001'), BarcodeFormat.internal);
    });
    test('Code 39 charset detects as code39', () {
      expect(detectBarcodeFormat('ABC-123'), BarcodeFormat.code39);
    });
    test('mixed-case printable text detects as code128', () {
      expect(detectBarcodeFormat('Abc123-x'), BarcodeFormat.code128);
    });
    test('empty detects as unknown', () {
      expect(detectBarcodeFormat('  '), BarcodeFormat.unknown);
    });
  });

  group('GS1 check digits', () {
    test('EAN-13 check digit: 5901234123457 is valid', () {
      expect(isValidGs1Code('5901234123457'), isTrue);
      expect(gs1CheckDigit('590123412345'), 7);
    });
    test('EAN-13 with wrong check digit is invalid', () {
      expect(isValidGs1Code('5901234123458'), isFalse);
    });
    test('demo barcodes are GS1-valid', () {
      // The Phase 2 seed uses check-digit-correct EAN-13 codes.
      expect(isValidGs1Code('8901030895005'), isTrue);
      expect(isValidGs1Code('8901030895128'), isTrue);
    });
    test('EAN-8: 96385074 is valid, 96385075 is not', () {
      expect(isValidGs1Code('96385074'), isTrue);
      expect(isValidGs1Code('96385075'), isFalse);
    });
    test('UPC-A: 036000291452 is valid', () {
      expect(isValidGs1Code('036000291452'), isTrue);
      expect(isValidGs1Code('036000291453'), isFalse);
    });
    test('UPC-E expands and validates', () {
      // 123456 + check 5 expands to UPC-A 012345600005 (GS1 check = 5).
      final expanded = expandUpce('123456', checkDigit: 5);
      expect(expanded, '012345600005');
      expect(isValidGs1Code(expanded!), isTrue);
      // Wrong check digit does not expand.
      expect(expandUpce('123456', checkDigit: 1), isNull);
    });
  });

  group('Code 39 / Code 128', () {
    test('Code 39 charset valid, lowercase accepted', () {
      expect(isValidCode39('ABC-123'), isTrue);
      expect(isValidCode39('abc 123'), isTrue);
      expect(isValidCode39('ABC!'), isFalse);
    });
    test('Code 39 mod-43 check char', () {
      expect(code39CheckChar('A'), 'A'); // 'A' = 10, 10 % 43 = 10 -> 'A'
    });
    test('Code 128 printable ASCII valid, control chars invalid', () {
      expect(isValidCode128('Abc-123_x'), isTrue);
      expect(isValidCode128('bad\u0001code'), isFalse);
    });
  });

  group('Barcode normalization', () {
    test('digit codes strip spaces and hyphens', () {
      expect(normalizeBarcode('8901 0308-9500 8'), '8901030895008');
    });
    test('Code 39 strips spaces', () {
      expect(normalizeBarcode('ABC 123'), 'ABC123');
    });
    test('Code 128 preserves case', () {
      expect(normalizeBarcode('Abc123-x'), 'Abc123-x');
    });
  });

  group('Barcode validation', () {
    test('valid EAN-13 passes, bad check digit fails', () {
      expect(validateBarcode('8901030895005'), isNull);
      expect(validateBarcode('8901030895008'), contains('check digit'));
    });
    test('empty and overlong fail', () {
      expect(validateBarcode(''), isNotNull);
      expect(validateBarcode('x' * 49), isNotNull);
    });
  });

  group('SKU', () {
    test('normalization trims, uppercases, collapses spaces', () {
      expect(normalizeSku('  tata-salt  1kg '), 'TATA-SALT-1KG');
      expect(normalizeSku('abc 123'), 'ABC-123');
    });
    test('validation rejects empty and bad characters', () {
      expect(validateSku(''), isNotNull);
      expect(validateSku('ABC!'), isNotNull);
      expect(validateSku('ABC-123'), isNull);
    });
    test('generated SKU format', () {
      expect(
        generateSku(categoryCode: 'Grocery', sequence: 1),
        'RRT-GROC-000001',
      );
      expect(
        generateSku(categoryCode: 'Electronics', sequence: 42),
        'RRT-ELEC-000042',
      );
      expect(generateSku(categoryCode: '', sequence: 3), 'RRT-GEN-000003');
    });
    test('brand normalization dedupes casing and whitespace', () {
      expect(normalizeBrandName('  Tata   Sons '), 'tata sons');
      expect(normalizeBrandName('TATA'), 'tata');
    });
  });

  group('Money parsing', () {
    test('parses rupees and paise', () {
      expect(parseMoneyToPaise('123.45'), 12345);
      expect(parseMoneyToPaise('123'), 12300);
      expect(parseMoneyToPaise('₹1,234.50'), 123450);
      expect(parseMoneyToPaise('0.99'), 99);
    });
    test('rejects invalid amounts', () {
      expect(parseMoneyToPaise(''), isNull);
      expect(parseMoneyToPaise('12.345'), isNull);
      expect(parseMoneyToPaise('abc'), isNull);
      expect(parseMoneyToPaise('-5'), isNull);
    });
    test('round-trips through input formatting', () {
      expect(formatPaiseForInput(12345), '123.45');
      expect(formatPaiseForInput(100), '1.00');
    });
  });

  group('Validation', () {
    test('product validation catches the main rules', () {
      final errors = validateProduct(
        name: '',
        sku: 'BAD!',
        purchaseCostPaise: -1,
        sellingPricePaise: 100,
        mrpPaise: 50,
        reorderLevel: -1,
        unit: 'pcs',
        hsn: '12A',
      );
      expect(errors.length, greaterThanOrEqualTo(5));
    });
    test('valid product has no errors', () {
      expect(
        validateProduct(
          name: 'Test',
          sku: 'T-1',
          purchaseCostPaise: 100,
          sellingPricePaise: 150,
          mrpPaise: 200,
          reorderLevel: 0,
          unit: 'pcs',
          hsn: '1006',
        ),
        isEmpty,
      );
    });
    test('HSN validation: 4/6/8 digits only', () {
      expect(validateHsn('1006'), isNull);
      expect(validateHsn('123'), isNotNull);
      expect(validateHsn('12A4'), isNotNull);
    });
    test('tax profile: CGST+SGST must equal rate, IGST must equal rate', () {
      expect(
        validateTaxProfile(
          name: 'GST 18%',
          rateBps: 1800,
          cgstBps: 900,
          sgstBps: 900,
          igstBps: 1800,
        ),
        isEmpty,
      );
      expect(
        validateTaxProfile(
          name: 'Bad',
          rateBps: 1800,
          cgstBps: 800,
          sgstBps: 900,
          igstBps: 1800,
        ),
        isNotEmpty,
      );
    });
    test('category self-parent and cycle flags', () {
      expect(
        validateCategory(name: 'X', parentId: 'id-1', categoryId: 'id-1'),
        isNotEmpty,
      );
      expect(
        validateCategory(
          name: 'X',
          parentId: 'id-2',
          categoryId: 'id-1',
          parentCreatesCycle: true,
        ),
        isNotEmpty,
      );
    });
  });
}
