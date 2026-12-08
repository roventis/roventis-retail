// Pure validation for catalog entities. Every function returns a list of
// human-readable errors (empty = valid). Services call these before any
// database write; widgets call them for inline form errors.
// Money is always integer paise here — no `double` anywhere.

import 'sku.dart';

/// Parses a money string typed by the user ("123.45", "123", "₹123.45")
/// into integer paise. Returns null when the text is not a valid amount.
int? parseMoneyToPaise(String raw) {
  var text = raw.trim().replaceAll('₹', '').replaceAll(',', '').trim();
  if (text.isEmpty) return null;
  final match = RegExp(r'^(\d+)(\.(\d{1,2}))?$').firstMatch(text);
  if (match == null) return null;
  final rupees = int.parse(match.group(1)!);
  final paisePart = match.group(3);
  final paise = paisePart == null ? 0 : int.parse(paisePart.padRight(2, '0'));
  return rupees * 100 + paise;
}

/// Formats integer paise for an editable text field: "123.45".
String formatPaiseForInput(int paise) {
  final rupees = paise ~/ 100;
  final rest = (paise % 100).toString().padLeft(2, '0');
  return '$rupees.$rest';
}

List<String> validateProduct({
  required String name,
  required String sku,
  required int purchaseCostPaise,
  required int sellingPricePaise,
  required int mrpPaise,
  required int reorderLevel,
  required String unit,
  String? hsn,
  bool taxProfileExists = true,
  bool categoryExists = true,
  bool categoryIsActive = true,
  bool brandExists = true,
}) {
  final errors = <String>[];
  if (name.trim().isEmpty) errors.add('Product name cannot be empty.');
  if (name.trim().length > 120) {
    errors.add('Product name is too long (max 120 characters).');
  }
  final skuError = validateSku(sku);
  if (skuError != null) errors.add(skuError);
  if (purchaseCostPaise < 0) {
    errors.add('Purchase cost cannot be negative.');
  }
  if (sellingPricePaise < 0) {
    errors.add('Selling price cannot be negative.');
  }
  if (mrpPaise < 0) errors.add('MRP cannot be negative.');
  if (mrpPaise > 0 && sellingPricePaise > mrpPaise) {
    errors.add('Selling price cannot exceed MRP.');
  }
  if (reorderLevel < 0) errors.add('Reorder level cannot be negative.');
  if (!kUnits.contains(unit) && unit.trim().isEmpty) {
    errors.add('Unit of measurement is required.');
  }
  if (hsn != null && hsn.trim().isNotEmpty) {
    final hsnError = validateHsn(hsn);
    if (hsnError != null) errors.add(hsnError);
  }
  if (!taxProfileExists) errors.add('The selected tax profile does not exist.');
  if (!categoryExists) errors.add('The selected category does not exist.');
  if (categoryExists && !categoryIsActive) {
    errors.add('Product cannot use an archived category.');
  }
  if (!brandExists) errors.add('The selected brand does not exist.');
  return errors;
}

List<String> validateVariant({
  required String name,
  required String sku,
  required int sellingPricePaise,
  required int purchaseCostPaise,
  required int mrpPaise,
  required List<VariantAttribute> attributes,
}) {
  final errors = <String>[];
  if (name.trim().isEmpty) errors.add('Variant name cannot be empty.');
  final skuError = validateSku(sku);
  if (skuError != null) errors.add(skuError);
  if (sellingPricePaise < 0) {
    errors.add('Variant selling price cannot be negative.');
  }
  if (purchaseCostPaise < 0) {
    errors.add('Variant purchase cost cannot be negative.');
  }
  if (mrpPaise < 0) errors.add('Variant MRP cannot be negative.');
  if (mrpPaise > 0 && sellingPricePaise > mrpPaise) {
    errors.add('Variant selling price cannot exceed MRP.');
  }
  for (final attr in attributes) {
    if (attr.name.trim().isEmpty || attr.value.trim().isEmpty) {
      errors.add('Variant attributes need both a name and a value.');
      break;
    }
    if (attr.name.trim().length > 40 || attr.value.trim().length > 40) {
      errors.add(
        'Variant attribute names and values are limited to 40 characters.',
      );
      break;
    }
  }
  final names = attributes.map((a) => a.name.trim().toLowerCase()).toList();
  if (names.toSet().length != names.length) {
    errors.add('Variant attribute names must be unique.');
  }
  return errors;
}

/// A structured variant attribute (e.g. Size = Large). Stored as a JSON
/// list of these pairs — never arbitrary JSON.
class VariantAttribute {
  final String name;
  final String value;

  const VariantAttribute({required this.name, required this.value});

  Map<String, String> toJson() => {'name': name, 'value': value};

  factory VariantAttribute.fromJson(Map<String, dynamic> json) {
    return VariantAttribute(
      name: (json['name'] ?? '').toString(),
      value: (json['value'] ?? '').toString(),
    );
  }

  @override
  String toString() => '$name: $value';
}

List<String> validateCategory({
  required String name,
  required String? parentId,
  required String categoryId,
  bool parentCreatesCycle = false,
}) {
  final errors = <String>[];
  if (name.trim().isEmpty) errors.add('Category name cannot be empty.');
  if (name.trim().length > 80) {
    errors.add('Category name is too long (max 80 characters).');
  }
  if (parentId != null) {
    if (parentId == categoryId) {
      errors.add('A category cannot be its own parent.');
    } else if (parentCreatesCycle) {
      errors.add('This parent would create a circular category hierarchy.');
    }
  }
  return errors;
}

List<String> validateBrand({required String name}) {
  final errors = <String>[];
  if (name.trim().isEmpty) errors.add('Brand name cannot be empty.');
  if (name.trim().length > 80) {
    errors.add('Brand name is too long (max 80 characters).');
  }
  return errors;
}

/// HSN/SAC validation is configurable: by default, 4–8 digits.
/// [allowedLengths] can be overridden from settings later; the rule is
/// data, not a hard-coded tax law.
List<String> validateHsnCode(
  String code, {
  List<int> allowedLengths = const [4, 6, 8],
}) {
  final errors = <String>[];
  final trimmed = code.trim();
  if (trimmed.isEmpty) {
    errors.add('HSN/SAC code cannot be empty.');
    return errors;
  }
  if (!RegExp(r'^\d+$').hasMatch(trimmed)) {
    errors.add('HSN/SAC code must contain digits only.');
  } else if (!allowedLengths.contains(trimmed.length)) {
    errors.add(
      'HSN/SAC code must be ${allowedLengths.join(', ')} digits long.',
    );
  }
  return errors;
}

/// Validates the HSN value stored on a product (4–8 digits, or empty).
String? validateHsn(String hsn) {
  final errors = validateHsnCode(hsn);
  return errors.isEmpty ? null : errors.first;
}

List<String> validateTaxProfile({
  required String name,
  required int rateBps,
  required int cgstBps,
  required int sgstBps,
  required int igstBps,
  DateTime? effectiveFrom,
  DateTime? effectiveTo,
}) {
  final errors = <String>[];
  if (name.trim().isEmpty) errors.add('Tax profile name cannot be empty.');
  if (rateBps < 0 || rateBps > 10000) {
    errors.add('Tax rate must be between 0% and 100%.');
  }
  if (cgstBps < 0 || sgstBps < 0 || igstBps < 0) {
    errors.add('Tax components cannot be negative.');
  }
  if (cgstBps + sgstBps != rateBps) {
    errors.add('CGST + SGST must equal the total rate.');
  }
  if (igstBps != rateBps) {
    errors.add('IGST must equal the total rate.');
  }
  if (effectiveFrom != null &&
      effectiveTo != null &&
      effectiveTo.isBefore(effectiveFrom)) {
    errors.add('Effective end date cannot be before the start date.');
  }
  return errors;
}
