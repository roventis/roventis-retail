/// GST calculation — pure integer-paise arithmetic, no database, no UI.
///
/// Rounding policy (documented in docs/phase_3/PHASE_3_GST_CALCULATIONS.md):
/// - Half-up rounding everywhere (`(n + d ~/ 2) ~/ d` for non-negative n).
/// - Exclusive: tax = round_half_up(taxable x rate / 10000).
/// - Inclusive: taxable = round_half_up(price x 10000 / (10000 + rate));
///   tax = price - taxable.
/// - The computed tax is then SPLIT, never independently rounded per
///   component: CGST = round_half_up(tax x cgstBps / rateBps),
///   SGST = tax - CGST, so CGST + SGST always equals the tax exactly.
///   IGST takes the whole tax. Tax profiles are validated (Phase 2) so
///   cgstBps + sgstBps == rateBps and igstBps == rateBps.
/// - No bill-level rupee rounding in Phase 3: the grand total is the exact
///   sum of rounded line totals; round-off is always 0.
///
/// Rates are NEVER hardcoded here: every function takes the rate (basis
/// points) and the split from the caller's tax-profile snapshot. GST rates
/// are configurable data; business owners must validate classifications
/// and rules with a qualified tax professional.
library;

/// Intra-state supply (CGST + SGST) or inter-state supply (IGST).
enum SupplyType { intra, inter }

/// The tax configuration that applies to one cart line at sale time.
/// Snapshotted into the sale item so later profile edits never rewrite
/// history.
class TaxSnapshot {
  final String? profileId;
  final String profileName;
  final int rateBps;
  final int cgstBps;
  final int sgstBps;
  final int igstBps;
  final bool isInclusive;

  const TaxSnapshot({
    required this.profileId,
    required this.profileName,
    required this.rateBps,
    required this.cgstBps,
    required this.sgstBps,
    required this.igstBps,
    required this.isInclusive,
  });

  /// No tax profile: 0% GST, treated as exclusive (tax is zero either way).
  static const TaxSnapshot zero = TaxSnapshot(
    profileId: null,
    profileName: 'No tax',
    rateBps: 0,
    cgstBps: 0,
    sgstBps: 0,
    igstBps: 0,
    isInclusive: true,
  );
}

/// A tax amount split into its components. Exactly one of the two
/// conventions is non-zero: intra-state fills cgst/sgst, inter-state
/// fills igst.
class TaxSplit {
  final int cgstPaise;
  final int sgstPaise;
  final int igstPaise;

  const TaxSplit({
    required this.cgstPaise,
    required this.sgstPaise,
    required this.igstPaise,
  });

  const TaxSplit.zero() : cgstPaise = 0, sgstPaise = 0, igstPaise = 0;

  int get totalPaise => cgstPaise + sgstPaise + igstPaise;
}

/// Half-up division for non-negative integers.
int roundHalfUpDiv(int numerator, int denominator) {
  if (numerator < 0 || denominator <= 0) {
    throw ArgumentError(
      'roundHalfUpDiv expects a non-negative numerator and a positive '
      'denominator (got $numerator / $denominator)',
    );
  }
  return (numerator + denominator ~/ 2) ~/ denominator;
}

/// Tax embedded in a tax-INCLUSIVE amount at [rateBps].
/// tax = amount - round_half_up(amount x 10000 / (10000 + rateBps)).
int inclusiveTaxPortion(int amountPaise, int rateBps) {
  if (amountPaise < 0) {
    throw ArgumentError('amount must not be negative: $amountPaise');
  }
  if (rateBps < 0 || rateBps > 10000) {
    throw ArgumentError('rateBps out of range: $rateBps');
  }
  if (rateBps == 0) return 0;
  final divisor = 10000 + rateBps;
  final net = roundHalfUpDiv(amountPaise * 10000, divisor);
  return amountPaise - net;
}

/// Tax to add on a tax-EXCLUSIVE amount at [rateBps].
int exclusiveTax(int taxablePaise, int rateBps) {
  if (taxablePaise < 0) {
    throw ArgumentError('taxable amount must not be negative: $taxablePaise');
  }
  if (rateBps < 0 || rateBps > 10000) {
    throw ArgumentError('rateBps out of range: $rateBps');
  }
  return roundHalfUpDiv(taxablePaise * rateBps, 10000);
}

/// Split [taxPaise] into CGST/SGST (intra-state) or IGST (inter-state).
/// The split is derived from the already-rounded tax so the components
/// always sum to exactly [taxPaise].
TaxSplit splitTax({
  required int taxPaise,
  required SupplyType supply,
  required int rateBps,
  required int cgstBps,
  required int sgstBps,
}) {
  if (taxPaise < 0) {
    throw ArgumentError('tax must not be negative: $taxPaise');
  }
  if (rateBps < 0 || rateBps > 10000) {
    throw ArgumentError('rateBps out of range: $rateBps');
  }
  if (taxPaise == 0 || rateBps == 0) return const TaxSplit.zero();
  if (supply == SupplyType.inter) {
    return TaxSplit(cgstPaise: 0, sgstPaise: 0, igstPaise: taxPaise);
  }
  final cgst = roundHalfUpDiv(taxPaise * cgstBps, rateBps);
  return TaxSplit(cgstPaise: cgst, sgstPaise: taxPaise - cgst, igstPaise: 0);
}
