import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../barcode/barcode.dart';
import '../database/app_database.dart';
import '../../features/catalog/barcode_service.dart';

/// Terminator key the scanner is configured to send after a barcode.
enum ScannerTerminator { enter, tab }

/// Scanner configuration, persisted in the settings table as JSON.
/// Defaults match the most common HID wedge setup: Enter terminator,
/// no prefix/suffix, 48-char max, 120 ms inter-key gap (scanners type at
/// ~5–15 ms per key; humans type slower), 2 s duplicate window.
class ScannerConfig {
  final ScannerTerminator terminator;
  final String prefix;
  final String suffix;
  final int maxLength;
  final int interKeyGapMs;
  final int duplicateWindowMs;

  const ScannerConfig({
    this.terminator = ScannerTerminator.enter,
    this.prefix = '',
    this.suffix = '',
    this.maxLength = 48,
    this.interKeyGapMs = 120,
    this.duplicateWindowMs = 2000,
  });

  factory ScannerConfig.fromJson(Map<String, dynamic> json) {
    return ScannerConfig(
      terminator: json['terminator'] == 'tab'
          ? ScannerTerminator.tab
          : ScannerTerminator.enter,
      prefix: (json['prefix'] ?? '').toString(),
      suffix: (json['suffix'] ?? '').toString(),
      maxLength: (json['maxLength'] as num?)?.toInt() ?? 48,
      interKeyGapMs: (json['interKeyGapMs'] as num?)?.toInt() ?? 120,
      duplicateWindowMs: (json['duplicateWindowMs'] as num?)?.toInt() ?? 2000,
    );
  }

  Map<String, dynamic> toJson() => {
    'terminator': terminator.name,
    'prefix': prefix,
    'suffix': suffix,
    'maxLength': maxLength,
    'interKeyGapMs': interKeyGapMs,
    'duplicateWindowMs': duplicateWindowMs,
  };
}

enum ScannerStatus { idle, capturing, ready }

/// A completed scan event.
class ScanResult {
  /// Raw characters as typed by the wedge (after prefix/suffix stripping).
  final String raw;

  /// Normalized barcode (see core/barcode/barcode.dart).
  final String normalized;
  final DateTime at;

  /// True when the same code was scanned inside the duplicate window.
  final bool isDuplicate;

  /// True when the input arrived as a fast wedge burst (scanner-like);
  /// false when it came from slow manual typing or onSubmitted.
  final bool fromScanner;

  const ScanResult({
    required this.raw,
    required this.normalized,
    required this.at,
    this.isDuplicate = false,
    this.fromScanner = true,
  });
}

/// Keyboard-wedge barcode scanner service.
///
/// The scanner is a HID keyboard: it types the barcode characters into the
/// focused field and ends with a terminator (Enter/Tab). This service owns
/// the state machine; the UI owns a focused TextField and forwards
/// KeyDownEvents here, plus onSubmitted for manual entry.
///
/// It deliberately does NOT globally capture keyboard input: it only
/// processes events while [capturing] is true (the scanner field is
/// focused), and it never consumes application shortcuts while inactive.
class BarcodeScannerService {
  final AppDatabase db;
  final BarcodeService barcodes;

  ScannerConfig config = const ScannerConfig();
  ScannerStatus status = ScannerStatus.idle;
  bool get capturing => _capturing;
  bool _capturing = false;

  final _scans = StreamController<ScanResult>.broadcast();
  Stream<ScanResult> get scans => _scans.stream;

  ScanResult? lastScan;
  DateTime? _lastKeyAt;
  final _buffer = StringBuffer();
  bool _burstWasFast = true;
  String? _lastEmittedNormalized;
  DateTime? _lastEmittedAt;

  BarcodeScannerService({required this.db, required this.barcodes});

  Future<void> loadConfig() async {
    final raw = await db.getSetting('scanner_config');
    if (raw != null && raw.isNotEmpty) {
      try {
        config = ScannerConfig.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
      } catch (_) {
        config = const ScannerConfig();
      }
    }
  }

  Future<void> saveConfig(ScannerConfig next) async {
    config = next;
    await db.setSetting('scanner_config', jsonEncode(next.toJson()));
  }

  void startListening() {
    _capturing = true;
    status = ScannerStatus.capturing;
    _buffer.clear();
    _lastKeyAt = null;
    _burstWasFast = true;
  }

  void stopListening() {
    _capturing = false;
    status = ScannerStatus.idle;
    _buffer.clear();
  }

  /// Feeds one key event from the focused scanner field.
  /// Returns true when the event completed a scan (and was consumed).
  /// [at] is injectable for tests; defaults to now.
  bool handleKeyEvent(KeyEvent event, {DateTime? at}) {
    if (!_capturing) return false;
    if (event is! KeyDownEvent) return false;
    final now = at ?? DateTime.now();

    final isTerminator =
        (config.terminator == ScannerTerminator.enter &&
            event.logicalKey == LogicalKeyboardKey.enter) ||
        (config.terminator == ScannerTerminator.tab &&
            event.logicalKey == LogicalKeyboardKey.tab);
    if (isTerminator) {
      if (_buffer.isEmpty) return false;
      _completeScan(now, fromScanner: _burstWasFast);
      return true;
    }

    final char = event.character;
    if (char == null || char.isEmpty) return false;
    // Inter-key timing: a gap above the threshold means a human is typing,
    // not a wedge burst. The buffer is kept (the field still shows the
    // text) but the burst is flagged as manual.
    if (_lastKeyAt != null &&
        now.difference(_lastKeyAt!).inMilliseconds > config.interKeyGapMs) {
      _burstWasFast = false;
    }
    _lastKeyAt = now;
    if (_buffer.length < config.maxLength) _buffer.write(char);
    return false;
  }

  /// Manual entry path (TextField onSubmitted, or a burst flagged manual).
  /// Never auto-completes as a scanner scan.
  void handleSubmitted(String value, {DateTime? at}) {
    final now = at ?? DateTime.now();
    final raw = _stripAffixes(value.trim());
    if (raw.isEmpty) return;
    _emit(raw, now, fromScanner: false);
  }

  void _completeScan(DateTime now, {required bool fromScanner}) {
    final raw = _stripAffixes(_buffer.toString());
    _buffer.clear();
    _lastKeyAt = null;
    _burstWasFast = true;
    if (raw.isEmpty) return;
    _emit(raw, now, fromScanner: fromScanner);
  }

  String _stripAffixes(String value) {
    var v = value;
    if (config.prefix.isNotEmpty && v.startsWith(config.prefix)) {
      v = v.substring(config.prefix.length);
    }
    if (config.suffix.isNotEmpty && v.endsWith(config.suffix)) {
      v = v.substring(0, v.length - config.suffix.length);
    }
    return v;
  }

  void _emit(String raw, DateTime now, {required bool fromScanner}) {
    final normalized = normalizeBarcode(raw);
    final isDuplicate =
        _lastEmittedNormalized == normalized &&
        _lastEmittedAt != null &&
        now.difference(_lastEmittedAt!).inMilliseconds <=
            config.duplicateWindowMs;
    final result = ScanResult(
      raw: raw,
      normalized: normalized,
      at: now,
      isDuplicate: isDuplicate,
      fromScanner: fromScanner,
    );
    _lastEmittedNormalized = normalized;
    _lastEmittedAt = now;
    lastScan = result;
    status = ScannerStatus.ready;
    _scans.add(result);
  }

  /// Looks the last scan up in the catalog and records a scan event.
  Future<BarcodeLookup?> lookupLast() async {
    final scan = lastScan;
    if (scan == null) return null;
    final store = await db.getStore();
    final found = await barcodes.lookup(scan.normalized);
    if (store != null) {
      await db
          .into(db.scanEvents)
          .insert(
            ScanEventsCompanion.insert(
              id: const Uuid().v4(),
              storeId: store.id,
              barcodeNormalized: scan.normalized,
              result: found == null ? 'unknown' : 'found',
              productId: Value(found?.product.id),
              createdAt: scan.at,
            ),
          );
    }
    return found;
  }

  void clearLastScan() {
    lastScan = null;
    status = _capturing ? ScannerStatus.capturing : ScannerStatus.idle;
  }

  void dispose() {
    _scans.close();
  }
}
