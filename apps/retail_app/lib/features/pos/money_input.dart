/// Parsing and formatting of money / percentage text entered by the
/// cashier. Integer arithmetic only — a `double` must never carry money
/// (binary floating point cannot represent paise exactly).
library;

/// Parse a rupees amount typed by the cashier ("28", "28.5", "28.50")
/// into integer paise. Returns null for empty, negative, malformed, or
/// more-than-2-decimal input.
int? parseRupeesToPaise(String input) {
  final s = input.trim();
  if (s.isEmpty) return null;
  if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(s)) return null;
  final parts = s.split('.');
  final rupees = int.tryParse(parts[0]);
  if (rupees == null) return null;
  final paisePart = parts.length == 2 ? parts[1].padRight(2, '0') : '00';
  final paise = int.tryParse(paisePart);
  if (paise == null) return null;
  return rupees * 100 + paise;
}

/// Parse a percentage typed by the cashier ("10", "12.5") into basis
/// points (1000, 1250). Returns null for empty, negative, malformed, or
/// more-than-2-decimal input. Range validation (0–100%) is the caller's
/// job — the discount service rejects out-of-range values.
int? parsePercentToBps(String input) {
  final s = input.trim();
  if (s.isEmpty) return null;
  if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(s)) return null;
  final parts = s.split('.');
  final whole = int.tryParse(parts[0]);
  if (whole == null) return null;
  final fracPart = parts.length == 2 ? parts[1].padRight(2, '0') : '00';
  final frac = int.tryParse(fracPart);
  if (frac == null) return null;
  return whole * 100 + frac;
}

/// Format integer paise as the plain rupees string a cashier types
/// ("2800" paise -> "28", "2850" -> "28.50"). Used to prefill amount
/// fields; display formatting elsewhere uses Money.format().
String formatPaiseAsRupeesInput(int paise) {
  final rupees = paise ~/ 100;
  final remainder = paise % 100;
  if (remainder == 0) return '$rupees';
  return '$rupees.${remainder.toString().padLeft(2, '0')}';
}
