/// SKU normalization, validation, and generation.
///
/// Normalization (what the SKU registry enforces): trim, uppercase,
/// collapse any run of whitespace to a single `-`. Two SKUs that differ
/// only by case or spacing are the same SKU.
String normalizeSku(String raw) {
  return raw.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '-');
}

/// Normalizes a brand name for duplicate prevention: trim, collapse
/// internal whitespace to single spaces, lowercase for comparison.
String normalizeBrandName(String raw) {
  return raw.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
}

/// SKU validation. Returns null when valid, otherwise a readable error.
String? validateSku(String raw) {
  final sku = raw.trim();
  if (sku.isEmpty) return 'SKU cannot be empty.';
  if (sku.length > 32) return 'SKU is too long (max 32 characters).';
  if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9 _\-/]*$').hasMatch(sku)) {
    return 'SKU may contain letters, digits, spaces, - _ / only.';
  }
  return null;
}

/// Generated SKU: `RRT-<CATEGORY>-000001`.
/// [categoryCode] is the category name upper-cased and stripped to
/// alphanumerics (max 4 chars, defaults to `GEN`); [sequence] is the
/// next free number for that category prefix (1-based). The caller must
/// verify availability against the SKU registry — generation alone does
/// not guarantee uniqueness.
String generateSku({required String categoryCode, required int sequence}) {
  final cleaned = categoryCode.toUpperCase().replaceAll(
    RegExp(r'[^A-Z0-9]'),
    '',
  );
  final code = cleaned.isEmpty ? 'GEN' : cleaned;
  final prefix = code.length > 4 ? code.substring(0, 4) : code;
  return 'RRT-$prefix-${sequence.toString().padLeft(6, '0')}';
}

/// Units of measurement supported by the catalog.
const List<String> kUnits = [
  'pcs',
  'kg',
  'g',
  'l',
  'ml',
  'm',
  'box',
  'pack',
  'set',
  'dozen',
];

/// Human labels for the unit codes.
String unitLabel(String unit) => switch (unit) {
  'pcs' => 'Pieces',
  'kg' => 'Kilograms',
  'g' => 'Grams',
  'l' => 'Litres',
  'ml' => 'Millilitres',
  'm' => 'Metres',
  'box' => 'Boxes',
  'pack' => 'Packs',
  'set' => 'Sets',
  'dozen' => 'Dozens',
  _ => unit,
};
