import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../app/theme/tokens.dart';
import '../../core/checkout/cart_calculation.dart';
import '../../core/money/money.dart';
import '../../shared/widgets/app_widgets.dart';
import '../checkout/checkout_service.dart';
import 'money_input.dart';

/// Payment dialog for the POS cart: cash, UPI and card tenders, split
/// payments, live change-due, and validation — all against the
/// already-calculated bill. The dialog never talks to the database
/// itself: [onSubmit] builds the checkout request and runs the atomic
/// transaction, and this dialog only reports the outcome.
///
/// UPI and card payments are recorded as MANUALLY CONFIRMED by the
/// cashier. There is no payment gateway in Phase 3 and nothing here
/// verifies a payment with a bank — the dialog says so explicitly.
class PaymentDialog extends StatefulWidget {
  final BillCalculation bill;
  final Future<CompletedSale> Function(List<PaymentInput> payments) onSubmit;
  final String? upiId;
  final String? storeName;

  const PaymentDialog({
    super.key,
    required this.bill,
    required this.onSubmit,
    this.upiId,
    this.storeName,
  });

  @override
  State<PaymentDialog> createState() => _PaymentDialogState();
}

class _TenderRow {
  final PaymentMethod method;
  final TextEditingController amount;
  final TextEditingController reference;

  _TenderRow(this.method, {String amountText = ''})
    : amount = TextEditingController(text: amountText),
      reference = TextEditingController();

  void dispose() {
    amount.dispose();
    reference.dispose();
  }
}

class _PaymentDialogState extends State<PaymentDialog> {
  late final List<_TenderRow> _rows;
  bool _processing = false;
  String? _error;

  int get _grandTotal => widget.bill.grandTotalPaise;

  @override
  void initState() {
    super.initState();
    _rows = [
      _TenderRow(
        PaymentMethod.cash,
        amountText: formatPaiseAsRupeesInput(_grandTotal),
      ),
    ];
  }

  @override
  void dispose() {
    for (final row in _rows) {
      row.dispose();
    }
    super.dispose();
  }

  List<int?> get _amounts =>
      _rows.map((r) => parseRupeesToPaise(r.amount.text)).toList();

  int _totalFor(PaymentMethod method) {
    var total = 0;
    for (var i = 0; i < _rows.length; i++) {
      if (_rows[i].method == method) total += _amounts[i] ?? 0;
    }
    return total;
  }

  /// Current validation error, or null when the tenders are acceptable.
  /// Mirrors the service's payment rules so the cashier gets feedback
  /// before the transaction is attempted; the service re-validates
  /// against the recomputed total regardless.
  String? get _validationError {
    if (_amounts.any((a) => a == null)) {
      return 'Enter a valid amount for each payment.';
    }
    if (_amounts.any((a) => a! <= 0)) {
      return 'Payment amounts must be greater than zero.';
    }
    final nonCash =
        _totalFor(PaymentMethod.upi) + _totalFor(PaymentMethod.card);
    if (nonCash > _grandTotal) {
      return 'UPI/card payments exceed the bill total.';
    }
    final tendered = _amounts.fold<int>(0, (a, b) => a + b!);
    if (tendered < _grandTotal) {
      return 'Received is short by ${Money(_grandTotal - tendered).format()}.';
    }
    return null;
  }

  int get _changeDue {
    final cash = _totalFor(PaymentMethod.cash);
    final nonCash =
        _totalFor(PaymentMethod.upi) + _totalFor(PaymentMethod.card);
    final change = cash - (_grandTotal - nonCash);
    return change > 0 ? change : 0;
  }

  Future<void> _completeSale() async {
    final error = _validationError;
    if (error != null || _processing) {
      setState(() => _error = error);
      return;
    }
    setState(() {
      _processing = true;
      _error = null;
    });
    final payments = [
      for (final row in _rows)
        PaymentInput(
          method: row.method,
          amountPaise: parseRupeesToPaise(row.amount.text)!,
          reference: row.reference.text.trim().isEmpty
              ? null
              : row.reference.text.trim(),
        ),
    ];
    try {
      final completed = await widget.onSubmit(payments);
      if (mounted) Navigator.of(context).pop(completed);
    } on CheckoutException catch (e) {
      // Cashier-safe message from the service; the cart stays intact
      // behind the dialog so the cashier can fix it and retry with the
      // same idempotency key.
      if (mounted) {
        setState(() {
          _processing = false;
          _error = e.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _processing = false;
          _error =
              'Checkout failed. The sale was not recorded — '
              'check the bill and try again.';
        });
      }
    }
  }

  void _addTender(PaymentMethod method) {
    setState(() {
      _rows.add(_TenderRow(method));
    });
  }

  @override
  Widget build(BuildContext context) {
    final error = _error ?? _validationError;
    final tendered = _amounts.fold<int>(0, (a, b) => a + (b ?? 0));
    final remaining = _grandTotal - tendered;
    final usedMethods = _rows.map((r) => r.method).toSet();

    return PopScope(
      canPop: !_processing,
      child: AlertDialog(
        title: const Text('Payment'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Amount due', style: AppText.h2),
                    Text(
                      Money(_grandTotal).format(),
                      style: AppText.moneyLarge,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                for (var i = 0; i < _rows.length; i++) _tenderRow(_rows[i], i),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.sm,
                  children: [
                    for (final method in PaymentMethod.values)
                      if (!usedMethods.contains(method))
                        OutlinedButton.icon(
                          onPressed: _processing
                              ? null
                              : () => _addTender(method),
                          icon: const Icon(Icons.add, size: 18),
                          label: Text('Add ${_methodLabel(method)}'),
                        ),
                  ],
                ),
                const Divider(height: AppSpacing.xl),
                _summaryRow('Tendered', Money(tendered).format()),
                if (remaining > 0)
                  _summaryRow(
                    'Remaining',
                    Money(remaining).format(),
                    valueColor: AppColors.danger,
                  ),
                if (remaining <= 0 && _changeDue > 0)
                  _summaryRow(
                    'Change due',
                    Money(_changeDue).format(),
                    valueColor: AppColors.success,
                  ),
                if (error != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    error,
                    style: AppText.body.copyWith(color: AppColors.danger),
                  ),
                ],
                if (widget.upiId != null &&
                    widget.upiId!.isNotEmpty &&
                    _totalFor(PaymentMethod.upi) > 0) ...[
                  const SizedBox(height: AppSpacing.md),
                  Center(
                    child: QrImageView(
                      data:
                          'upi://pay?pa=${Uri.encodeComponent(widget.upiId!)}&pn=${Uri.encodeComponent(widget.storeName ?? 'Roventis Retail')}&am=${(_totalFor(PaymentMethod.upi) / 100).toStringAsFixed(2)}&cu=INR',
                      size: 180,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  const Center(
                    child: Text(
                      'Scan with any UPI app, then confirm manually below.',
                      style: AppText.caption,
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                const Text(
                  'UPI and card payments are recorded as manually '
                  'confirmed by the cashier. No bank or payment gateway '
                  'verification is performed.',
                  style: AppText.caption,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _processing ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          AppButton(
            label: 'Complete sale',
            icon: Icons.check,
            isLoading: _processing,
            onPressed: _processing ? null : _completeSale,
          ),
        ],
      ),
    );
  }

  Widget _tenderRow(_TenderRow row, int index) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 76,
            child: Padding(
              padding: const EdgeInsets.only(top: AppSpacing.md),
              child: Text(
                _methodLabel(row.method),
                style: AppText.body.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          ),
          Expanded(
            child: TextField(
              key: Key('tender-amount-${row.method.name}'),
              controller: row.amount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Amount (₹)',
                hintText: '0.00',
              ),
              onChanged: (_) => setState(() => _error = null),
            ),
          ),
          if (row.method != PaymentMethod.cash) ...[
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: TextField(
                key: Key('tender-reference-${row.method.name}'),
                controller: row.reference,
                decoration: InputDecoration(
                  labelText: row.method == PaymentMethod.upi
                      ? 'UPI ref (optional)'
                      : 'Card ref (optional)',
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
          IconButton(
            icon: const Icon(Icons.close, size: 18),
            tooltip: 'Remove ${_methodLabel(row.method)} payment',
            onPressed: _processing || _rows.length == 1
                ? null
                : () => setState(() {
                    _rows.removeAt(index).dispose();
                  }),
          ),
        ],
      ),
    );
  }

  Widget _summaryRow(String label, String value, {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: AppText.body),
          Text(
            value,
            style: AppText.body.copyWith(
              fontWeight: FontWeight.w600,
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }

  String _methodLabel(PaymentMethod method) => switch (method) {
    PaymentMethod.cash => 'Cash',
    PaymentMethod.upi => 'UPI',
    PaymentMethod.card => 'Card',
  };
}
