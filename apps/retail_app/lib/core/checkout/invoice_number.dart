/// Invoice numbering — Indian financial year + configurable series prefix.
///
/// Format: `<SERIES>/<FY>/<SEQUENCE>` — e.g. `RVT/2026-27/000001`.
/// The series (prefix) is configurable via the `invoice_prefix` setting
/// (default `RVT`). The financial year is derived from the sale date,
/// never hardcoded: April 1 starts the new year (FY 2026-27 runs
/// 2026-04-01 .. 2027-03-31).
library;

/// Indian financial year for [date]: `2026-27` for any date from
/// 2026-04-01 through 2027-03-31.
String financialYearFor(DateTime date) {
  final year = date.year;
  if (date.month >= 4) {
    return '$year-${((year + 1) % 100).toString().padLeft(2, '0')}';
  }
  return '${year - 1}-${(year % 100).toString().padLeft(2, '0')}';
}

/// `RVT/2026-27/000001` — sequence is zero-padded to 6 digits.
String formatInvoiceNumber({
  required String series,
  required String financialYear,
  required int sequence,
}) {
  return '$series/$financialYear/${sequence.toString().padLeft(6, '0')}';
}

/// State code (2 digits) from a GSTIN, e.g. `29ABCDE1234F1Z5` -> `29`.
/// Returns null when the GSTIN is missing or malformed. The GSTIN's
/// first two digits are the state code by GSTIN definition — this is not
/// inference from a city or address.
String? stateCodeFromGstin(String? gstin) {
  if (gstin == null || gstin.length < 2) return null;
  final code = gstin.substring(0, 2);
  return RegExp(r'^[0-9]{2}$').hasMatch(code) ? code : null;
}

/// A 2-digit Indian state code is valid in the 01..38 range used by GST.
bool isValidStateCode(String? code) {
  if (code == null || !RegExp(r'^[0-9]{2}$').hasMatch(code)) return false;
  final n = int.parse(code);
  return n >= 1 && n <= 38;
}
