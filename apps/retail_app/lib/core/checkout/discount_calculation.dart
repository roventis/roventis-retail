/// Discounts — integer paise only, deterministic, clamped.
///
/// Supported in Phase 3 (no promotion/coupon engine):
/// - Fixed item discount (paise off the line).
/// - Percentage item discount (basis points of the line gross).
/// - Fixed bill discount (paise off the whole bill).
/// - Percentage bill discount (basis points of the post-item-discount
///   subtotal).
///
/// Rules: a discount is never negative and never exceeds the amount it
/// applies to; the taxable base can never go negative. A bill discount is
/// allocated across lines proportionally (see [allocateProportionally]);
/// the allocations always sum to exactly the bill discount.
library;

enum DiscountType { none, fixedPaise, percentBps }

/// One discount: either a fixed paise amount or a percentage (basis
/// points) of the amount it applies to.
class Discount {
  final DiscountType type;
  final int value; // paise for fixedPaise, bps for percentBps

  const Discount.none() : type = DiscountType.none, value = 0;

  const Discount.fixed(int paise)
    : type = DiscountType.fixedPaise,
      value = paise;

  const Discount.percent(int bps) : type = DiscountType.percentBps, value = bps;

  bool get isNone => type == DiscountType.none;

  /// The discount on [basePaise], clamped to [0, basePaise].
  /// Invalid configurations (negative value, percent > 100%) are clamped
  /// rather than throwing here — the service layer rejects them with a
  /// user-facing error before calculation; this keeps the pure math total.
  int amountOn(int basePaise) {
    if (basePaise < 0) {
      throw ArgumentError('base must not be negative: $basePaise');
    }
    if (isNone) return 0;
    final raw = switch (type) {
      DiscountType.fixedPaise => value,
      DiscountType.percentBps => (basePaise * value + 5000) ~/ 10000, // half-up
      DiscountType.none => 0,
    };
    if (raw <= 0) return 0;
    return raw > basePaise ? basePaise : raw;
  }
}

/// Allocate [totalDiscount] across lines with bases [bases],
/// proportionally, in integer paise. Largest-remainder distribution:
/// every line gets floor(total x base / totalBase); the leftover paise
/// (fewer than the number of lines) go one each to the lines with the
/// largest fractional remainders, ties broken by line order. The result
/// always sums to exactly [totalDiscount] (clamped to the sum of bases).
///
/// A zero total base (all lines free) allocates nothing.
List<int> allocateProportionally(int totalDiscount, List<int> bases) {
  if (totalDiscount < 0) {
    throw ArgumentError('discount must not be negative: $totalDiscount');
  }
  if (bases.any((b) => b < 0)) {
    throw ArgumentError('bases must not be negative: $bases');
  }
  final result = List<int>.filled(bases.length, 0);
  final totalBase = bases.fold<int>(0, (a, b) => a + b);
  if (totalBase == 0 || totalDiscount == 0) return result;
  final discount = totalDiscount > totalBase ? totalBase : totalDiscount;

  var allocated = 0;
  final remainders = <int>[];
  for (var i = 0; i < bases.length; i++) {
    final numerator = discount * bases[i];
    result[i] = numerator ~/ totalBase;
    remainders.add(numerator % totalBase);
    allocated += result[i];
  }
  var leftover = discount - allocated;
  final order = List<int>.generate(bases.length, (i) => i)
    ..sort((a, b) {
      // Largest remainder first; ties by line order (stable, deterministic).
      final byRemainder = remainders[b].compareTo(remainders[a]);
      return byRemainder != 0 ? byRemainder : a.compareTo(b);
    });
  for (final i in order) {
    if (leftover <= 0) break;
    result[i] += 1;
    leftover -= 1;
  }
  return result;
}
