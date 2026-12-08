import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme/tokens.dart';
import '../../core/scanner/scanner_service.dart';
import '../../shared/widgets/app_widgets.dart';
import '../catalog/barcode_service.dart';

/// Registry access for the barcode screens.
final barcodeServiceProvider = Provider<BarcodeService>((ref) {
  return BarcodeService(ref.watch(databaseProvider));
});

/// The HID wedge scanner service, built from the database + registry.
/// One instance per ProviderScope; disposed with it.
final scannerServiceProvider = Provider<BarcodeScannerService>((ref) {
  final service = BarcodeScannerService(
    db: ref.watch(databaseProvider),
    barcodes: ref.watch(barcodeServiceProvider),
  );
  // Fire-and-forget: defaults apply until the stored config arrives.
  unawaited(service.loadConfig());
  ref.onDispose(service.dispose);
  return service;
});

/// Keyboard-wedge capture field for the HID barcode scanner.
///
/// The scanner types into this focused [TextField] and ends with a
/// terminator (Enter/Tab). While the field is focused and capture is
/// started, key events are forwarded to [BarcodeScannerService]; the
/// service — not this widget — owns the burst/timing state machine.
///
/// Deliberately NOT a global keyboard hook: only this field forwards
/// key events to the service, so nothing is captured while another
/// field is focused or capture is stopped, and app shortcuts and normal
/// form typing are never interfered with. A completed wedge scan is
/// consumed in [TextField.onKeyEvent] (returning handled), which stops
/// the Enter key from also firing [TextField.onSubmitted] and emitting
/// the same scan twice. (This Flutter version has no `TextField.onKeyEvent`,
/// so the field is wrapped in a [Focus] whose `onKeyEvent` runs before
/// the field's default key bindings.)
class ScannerCaptureField extends ConsumerStatefulWidget {
  /// Called with every completed scan (wedge or manual entry).
  final ValueChanged<ScanResult>? onScan;

  /// Called when the user clears the last scan with the clear button.
  final VoidCallback? onClear;

  const ScannerCaptureField({super.key, this.onScan, this.onClear});

  @override
  ConsumerState<ScannerCaptureField> createState() =>
      _ScannerCaptureFieldState();
}

class _ScannerCaptureFieldState extends ConsumerState<ScannerCaptureField> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  StreamSubscription<ScanResult>? _scanSub;

  /// True when the terminator key already completed this scan and the
  /// following onSubmitted must be swallowed (see class doc).
  bool _suppressNextSubmit = false;

  BarcodeScannerService get _service => ref.read(scannerServiceProvider);

  @override
  void initState() {
    super.initState();
    _scanSub = _service.scans.listen((result) {
      _controller.clear();
      widget.onScan?.call(result);
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _scanSub?.cancel();
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _toggleCapture() {
    final service = _service;
    if (service.capturing) {
      service.stopListening();
    } else {
      service.startListening();
      _focusNode.requestFocus();
    }
    setState(() {});
  }

  void _clear() {
    _controller.clear();
    _service.clearLastScan();
    widget.onClear?.call();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final service = ref.watch(scannerServiceProvider);
    final capturing = service.capturing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Focus(
                onKeyEvent: (node, event) {
                  if (event is KeyDownEvent) {
                    final consumed = service.handleKeyEvent(event);
                    if (consumed) {
                      _suppressNextSubmit = true;
                      return KeyEventResult.handled;
                    }
                  }
                  return KeyEventResult.ignored;
                },
                child: TextField(
                  key: const Key('scanner-input'),
                  controller: _controller,
                  focusNode: _focusNode,
                  decoration: InputDecoration(
                    hintText: 'Scan a barcode or type it manually…',
                    prefixIcon: const Icon(Icons.qr_code_scanner),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.clear),
                      tooltip: 'Clear scanner field',
                      onPressed: _clear,
                    ),
                  ),
                  textInputAction: TextInputAction.done,
                  onSubmitted: (value) {
                    if (_suppressNextSubmit) {
                      // The wedge terminator already emitted this scan.
                      _suppressNextSubmit = false;
                      _controller.clear();
                      return;
                    }
                    service.handleSubmitted(value);
                    _controller.clear();
                  },
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            AppButton(
              label: capturing ? 'Stop scanning' : 'Start scanning',
              icon: Icons.qr_code_scanner,
              kind: capturing ? AppButtonKind.secondary : AppButtonKind.primary,
              onPressed: _toggleCapture,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          children: [
            StatusChip(
              label: capturing ? 'Listening' : 'Idle',
              color: capturing ? AppColors.success : AppColors.textSecondary,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                capturing
                    ? 'Capturing scanner input — scan now. Press Stop '
                          'scanning to end capture.'
                    : 'Start scanning to capture HID wedge input. '
                          'Manual entry works any time.',
                style: AppText.bodySmall.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
