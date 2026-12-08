import 'package:flutter/material.dart';

import '../../app/theme/tokens.dart';
import '../../core/checkout/discount_calculation.dart';
import '../../shared/widgets/app_widgets.dart';
import 'money_input.dart';

/// Small editor for one discount (per-line or bill-level): none, a fixed
/// rupees amount, or a percentage. Returns the chosen [Discount] via
/// Navigator.pop, or null when cancelled. The caller validates the
/// result (the cart notifier rejects negative / >100% values).
class DiscountEditorDialog extends StatefulWidget {
  final String title;
  final Discount current;
  final int maxFixedPaise; // fixed discounts above this are rejected here

  const DiscountEditorDialog({
    super.key,
    required this.title,
    required this.current,
    required this.maxFixedPaise,
  });

  @override
  State<DiscountEditorDialog> createState() => _DiscountEditorDialogState();
}

class _DiscountEditorDialogState extends State<DiscountEditorDialog> {
  late DiscountType _type;
  final _valueController = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    _type = widget.current.type;
    if (widget.current.type == DiscountType.fixedPaise) {
      _valueController.text = formatPaiseAsRupeesInput(widget.current.value);
    } else if (widget.current.type == DiscountType.percentBps) {
      final whole = widget.current.value ~/ 100;
      final frac = widget.current.value % 100;
      _valueController.text = frac == 0
          ? '$whole'
          : '$whole.${frac.toString().padLeft(2, '0')}';
    }
  }

  @override
  void dispose() {
    _valueController.dispose();
    super.dispose();
  }

  void _apply() {
    if (_type == DiscountType.none) {
      Navigator.of(context).pop(const Discount.none());
      return;
    }
    if (_type == DiscountType.fixedPaise) {
      final paise = parseRupeesToPaise(_valueController.text);
      if (paise == null) {
        setState(() => _error = 'Enter a valid amount, e.g. 10 or 10.50.');
        return;
      }
      if (paise > widget.maxFixedPaise) {
        setState(
          () => _error = 'Discount cannot exceed the amount it applies to.',
        );
        return;
      }
      Navigator.of(context).pop(Discount.fixed(paise));
      return;
    }
    final bps = parsePercentToBps(_valueController.text);
    if (bps == null || bps < 0 || bps > 10000) {
      setState(() => _error = 'Enter a percentage between 0 and 100.');
      return;
    }
    Navigator.of(context).pop(Discount.percent(bps));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SegmentedButton<DiscountType>(
              segments: const [
                ButtonSegment(value: DiscountType.none, label: Text('None')),
                ButtonSegment(
                  value: DiscountType.fixedPaise,
                  label: Text('Fixed ₹'),
                ),
                ButtonSegment(
                  value: DiscountType.percentBps,
                  label: Text('% off'),
                ),
              ],
              selected: {_type},
              onSelectionChanged: (selected) =>
                  setState(() => _type = selected.first),
            ),
            if (_type != DiscountType.none) ...[
              const SizedBox(height: AppSpacing.md),
              TextField(
                key: const Key('discount-value'),
                controller: _valueController,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: _type == DiscountType.fixedPaise
                      ? 'Discount amount (₹)'
                      : 'Discount (%)',
                  hintText: _type == DiscountType.fixedPaise
                      ? 'e.g. 10.50'
                      : 'e.g. 10',
                  errorText: _error,
                ),
                onSubmitted: (_) => _apply(),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        AppButton(label: 'Apply', onPressed: _apply),
      ],
    );
  }
}
