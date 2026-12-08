/// Barcode formats, normalization, and check-digit validation.
///
/// Rules (see docs/database/PHASE_2_SCHEMA_CHANGES.md):
/// - EAN-8 / EAN-13 / UPC-A / UPC-E: digits only, GS1 mod-10 check digit.
/// - Code 39: uppercase charset [A-Z0-9 .$/+%-], case-insensitive input is
///   upper-cased on normalization; mod-43 check digit is supported but
///   optional (most retail Code 39 labels carry no check digit).
/// - Code 128: printable ASCII, case preserved — normalization trims only.
/// - Internal: shop-generated codes, configurable pattern (default:
///   `RRT-` prefix + alphanumerics).
/// Normalization is what the database unique index enforces, so two
/// spellings of the same physical barcode must normalize identically.
enum BarcodeFormat {
  ean8,
  ean13,
  upca,
  upce,
  code39,
  code128,
  internal,
  unknown;

  String get label => switch (this) {
    BarcodeFormat.ean8 => 'EAN-8',
    BarcodeFormat.ean13 => 'EAN-13',
    BarcodeFormat.upca => 'UPC-A',
    BarcodeFormat.upce => 'UPC-E',
    BarcodeFormat.code39 => 'Code 39',
    BarcodeFormat.code128 => 'Code 128',
    BarcodeFormat.internal => 'Internal',
    BarcodeFormat.unknown => 'Unknown',
  };
}

/// Detects the format of a raw scanned/typed barcode value.
/// Digit codes are detected on the value with spaces/hyphens stripped
/// (keyboard wedges sometimes emit them). Code 39 is uppercase-only:
/// any lowercase letter makes the value Code 128 instead.
BarcodeFormat detectBarcodeFormat(String raw) {
  final value = raw.trim();
  if (value.isEmpty) return BarcodeFormat.unknown;
  final digitsOnly = value.replaceAll(RegExp(r'[\s-]'), '');
  if (RegExp(r'^\d+$').hasMatch(digitsOnly)) {
    return switch (digitsOnly.length) {
      8 => BarcodeFormat.ean8,
      12 => BarcodeFormat.upca,
      13 => BarcodeFormat.ean13,
      6 => BarcodeFormat.upce,
      _ => BarcodeFormat.unknown,
    };
  }
  if (value.toUpperCase().startsWith('RRT-')) return BarcodeFormat.internal;
  if (RegExp(r'^[A-Z0-9 .$/+%-]+$').hasMatch(value)) {
    return BarcodeFormat.code39;
  }
  if (value.codeUnits.every((c) => c >= 32 && c <= 126)) {
    return BarcodeFormat.code128;
  }
  return BarcodeFormat.unknown;
}

/// Normalizes a barcode for storage and uniqueness checks.
/// - Digit formats: strip spaces and hyphens (keyboard-wedge scanners
///   sometimes emit them).
/// - Code 39: uppercase, strip spaces.
/// - Code 128 / internal: trim only (case is significant for Code 128).
/// - Unknown: trim.
String normalizeBarcode(String raw) {
  final value = raw.trim();
  if (value.isEmpty) return '';
  final format = detectBarcodeFormat(value);
  return switch (format) {
    BarcodeFormat.ean8 ||
    BarcodeFormat.ean13 ||
    BarcodeFormat.upca ||
    BarcodeFormat.upce => value.replaceAll(RegExp(r'[\s-]'), ''),
    BarcodeFormat.code39 => value.toUpperCase().replaceAll(' ', ''),
    _ => value,
  };
}

/// GS1 mod-10 check digit for EAN-8 / EAN-13 / UPC-A.
/// [digitsWithoutCheck] is the code without its final check digit.
int gs1CheckDigit(String digitsWithoutCheck) {
  var sum = 0;
  // Weight 3,1,3,1... from the RIGHT, excluding the check digit position.
  for (var i = 0; i < digitsWithoutCheck.length; i++) {
    final digit = int.parse(
      digitsWithoutCheck[digitsWithoutCheck.length - 1 - i],
    );
    sum += digit * (i.isEven ? 3 : 1);
  }
  return (10 - (sum % 10)) % 10;
}

/// Validates a full digit code (including its check digit).
bool isValidGs1Code(String value) {
  final digits = value.replaceAll(RegExp(r'[\s-]'), '');
  if (!RegExp(r'^\d+$').hasMatch(digits)) return false;
  if (digits.length != 8 && digits.length != 12 && digits.length != 13) {
    return false;
  }
  final expected = gs1CheckDigit(digits.substring(0, digits.length - 1));
  return int.parse(digits[digits.length - 1]) == expected;
}

/// Expands a 6-digit UPC-E code to its 12-digit UPC-A form, then validates
/// the check digit. [upce] is the 6 data digits (without check digit) or
/// the 7 digits including a check digit; [checkDigit] may be supplied
/// separately. Returns the 12-digit UPC-A, or null if it cannot expand.
String? expandUpce(String upce, {int? checkDigit}) {
  final digits = upce.replaceAll(RegExp(r'[\s-]'), '');
  String data;
  int check;
  if (digits.length == 7) {
    data = digits.substring(0, 6);
    check = int.parse(digits[6]);
  } else if (digits.length == 6 && checkDigit != null) {
    data = digits;
    check = checkDigit;
  } else {
    return null;
  }
  if (!RegExp(r'^\d{6}$').hasMatch(data)) return null;
  final d = data.split('').map(int.parse).toList();
  final String expanded;
  switch (d[5]) {
    case 0:
    case 1:
    case 2:
      expanded = '${d[0]}${d[1]}${d[2]}${d[5]}0000${d[3]}${d[4]}';
    case 3:
      expanded = '${d[0]}${d[1]}${d[2]}${d[3]}00000${d[4]}';
    case 4:
      expanded = '${d[0]}${d[1]}${d[2]}${d[3]}${d[4]}00000';
    default:
      expanded = '${d[0]}${d[1]}${d[2]}${d[3]}${d[4]}${d[5]}0000';
  }
  final upca = '0$expanded$check';
  return isValidGs1Code(upca) ? upca : null;
}

/// Code 39 charset validation (characters only; check digit optional).
bool isValidCode39(String value) {
  final v = value.trim().toUpperCase();
  return v.isNotEmpty &&
      v.length <= 43 &&
      RegExp(r'^[A-Z0-9 .$/+%-]+$').hasMatch(v);
}

/// Code 39 mod-43 check digit for [data] (without the check character).
String code39CheckChar(String data) {
  const charset = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ-. \$ / + %';
  var sum = 0;
  for (final ch in data.toUpperCase().split('')) {
    sum += charset.indexOf(ch);
  }
  return charset[sum % 43];
}

/// Code 128: printable ASCII (32–126), no control characters, 1–48 chars.
bool isValidCode128(String value) {
  final v = value.trim();
  return v.isNotEmpty &&
      v.length <= 48 &&
      v.codeUnits.every((c) => c >= 32 && c <= 126);
}

/// Full validation for a barcode value in its detected format.
/// Returns null when valid, otherwise a human-readable error.
String? validateBarcode(String raw) {
  final value = raw.trim();
  if (value.isEmpty) return 'Barcode cannot be empty.';
  if (value.length > 48) return 'Barcode is too long (max 48 characters).';
  final format = detectBarcodeFormat(value);
  return switch (format) {
    BarcodeFormat.ean8 || BarcodeFormat.ean13 || BarcodeFormat.upca =>
      isValidGs1Code(value) ? null : 'Invalid ${format.label} check digit.',
    BarcodeFormat.upce =>
      expandUpce(value) != null ? null : 'Invalid UPC-E code.',
    BarcodeFormat.code39 =>
      isValidCode39(value)
          ? null
          : 'Code 39 allows only A–Z, 0–9, space and . \$ / + % -',
    BarcodeFormat.code128 =>
      isValidCode128(value)
          ? null
          : 'Code 128 allows printable ASCII only (max 48 characters).',
    BarcodeFormat.internal =>
      RegExp(r'^RRT-[A-Z0-9-]+$', caseSensitive: false).hasMatch(value)
          ? null
          : 'Internal barcodes use the form RRT-XXXX.',
    BarcodeFormat.unknown => value.length < 4 ? 'Barcode is too short.' : null,
  };
}
