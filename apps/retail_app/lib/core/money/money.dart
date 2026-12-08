import 'package:intl/intl.dart';

/// Money in integer paise. NEVER use `double` for money anywhere in the app.
///
/// All arithmetic is integer; rounding is explicit and half-up. Formatting
/// is the only place a decimal string appears, and it is display-only.
class Money implements Comparable<Money> {
  final int paise;

  const Money(this.paise);

  const Money.zero() : paise = 0;

  factory Money.rupees(int rupees) => Money(rupees * 100);

  factory Money.fromPaise(int paise) => Money(paise);

  Money operator +(Money other) => Money(paise + other.paise);

  Money operator -(Money other) => Money(paise - other.paise);

  Money operator *(int multiplier) => Money(paise * multiplier);

  /// Percentage of this amount, rounded half-up to the nearest paise.
  /// [rateBps] is basis points: 1800 = 18%.
  Money percent(int rateBps) {
    // (paise * rateBps + 5000) ~/ 10000  — half-up for non-negative values.
    // Negative amounts (refunds) round away from zero symmetrically.
    final numerator = paise * rateBps;
    final rounded = numerator >= 0
        ? (numerator + 5000) ~/ 10000
        : -((-numerator + 5000) ~/ 10000);
    return Money(rounded);
  }

  /// Portion of a tax-INCLUSIVE amount that is tax, at [rateBps].
  /// tax = total - total * 10000 / (10000 + rateBps), half-up.
  Money inclusiveTaxPortion(int rateBps) {
    if (rateBps == 0) return const Money.zero();
    final net = (paise * 10000 + (10000 + rateBps) ~/ 2) ~/ (10000 + rateBps);
    return Money(paise - net);
  }

  bool get isNegative => paise < 0;
  bool get isZero => paise == 0;

  @override
  int compareTo(Money other) => paise.compareTo(other.paise);

  @override
  bool operator ==(Object other) => other is Money && other.paise == paise;

  @override
  int get hashCode => paise.hashCode;

  /// ₹1,234.56 — Indian numbering, `en_IN`.
  String format() {
    final fmt = NumberFormat.currency(
      locale: 'en_IN',
      symbol: '₹',
      decimalDigits: 2,
    );
    return fmt.format(paise / 100);
  }

  /// Compact, no decimals when whole rupees: ₹1,235
  String formatCompact() {
    if (paise % 100 == 0) {
      final fmt = NumberFormat.currency(
        locale: 'en_IN',
        symbol: '₹',
        decimalDigits: 0,
      );
      return fmt.format(paise ~/ 100);
    }
    return format();
  }

  @override
  String toString() => 'Money($paise paise)';
}
