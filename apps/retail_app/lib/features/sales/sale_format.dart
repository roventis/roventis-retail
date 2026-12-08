import 'package:intl/intl.dart';

final _dateTimeFormat = DateFormat('dd MMM yyyy, HH:mm');
final _dateFormat = DateFormat('dd MMM yyyy');

/// Format a UTC sale timestamp in local time.
String formatSaleDateTime(DateTime utc) =>
    _dateTimeFormat.format(utc.toLocal());

/// Format a UTC sale timestamp's local calendar date.
String formatSaleDate(DateTime utc) => _dateFormat.format(utc.toLocal());

/// Quantity in milli-units (1000 = 1 unit) as a short string:
/// whole units print as integers, fractional units with up to 3 decimals.
String formatQuantityMilli(int milli) {
  if (milli % 1000 == 0) return '${milli ~/ 1000}';
  final units = (milli / 1000).toStringAsFixed(3);
  return units.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
}

const Map<String, String> paymentMethodLabels = {
  'cash': 'Cash',
  'upi': 'UPI',
  'card': 'Card',
};

String paymentMethodLabel(String method) =>
    paymentMethodLabels[method] ?? method;
