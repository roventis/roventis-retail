/// Typed application errors. UI maps these to user-facing messages;
/// raw exception text is never shown for database errors.
sealed class AppError implements Exception {
  final String message;
  const AppError(this.message);
  @override
  String toString() => '$runtimeType: $message';
}

class ValidationError extends AppError {
  const ValidationError(super.message);
}

class NotFoundError extends AppError {
  const NotFoundError(super.message);
}

class DuplicateBarcodeError extends AppError {
  final String barcode;
  const DuplicateBarcodeError(this.barcode)
    : super('Barcode $barcode is already assigned to another product.');
}

class DatabaseError extends AppError {
  const DatabaseError(super.message);
}

class InsufficientStockError extends AppError {
  const InsufficientStockError(super.message);
}
