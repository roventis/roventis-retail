import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roventis_retail/core/database/app_database.dart';
import 'package:roventis_retail/core/scanner/scanner_service.dart';
import 'package:roventis_retail/features/catalog/barcode_service.dart';

import 'test_setup.dart';

const _tataSalt = '8901030895005';
final _base = DateTime.utc(2026, 12, 8, 10, 0, 0);

KeyDownEvent _char(String c) => KeyDownEvent(
  logicalKey: LogicalKeyboardKey.keyA,
  physicalKey: PhysicalKeyboardKey.keyA,
  timeStamp: Duration.zero,
  character: c,
);

KeyDownEvent _enter() => const KeyDownEvent(
  logicalKey: LogicalKeyboardKey.enter,
  physicalKey: PhysicalKeyboardKey.enter,
  timeStamp: Duration.zero,
);

KeyDownEvent _tab() => const KeyDownEvent(
  logicalKey: LogicalKeyboardKey.tab,
  physicalKey: PhysicalKeyboardKey.tab,
  timeStamp: Duration.zero,
);

void main() {
  ensureSqlite3ForTests();

  late AppDatabase db;
  late BarcodeScannerService service;

  setUp(() async {
    db = AppDatabase.memory();
    await db.seedIfEmpty();
    service = BarcodeScannerService(db: db, barcodes: BarcodeService(db));
    await service.loadConfig();
    service.startListening();
  });

  tearDown(() async {
    service.dispose();
    await db.close();
  });

  /// Feeds [value] as a wedge burst (one key event per character, [gap]
  /// apart) followed by the configured terminator, and returns the scan
  /// the service emits. [at] is the timestamp of the first key.
  Future<ScanResult> feedWedge(
    String value, {
    DateTime? at,
    Duration gap = const Duration(milliseconds: 10),
    KeyDownEvent Function()? terminator,
  }) async {
    final future = service.scans.first;
    var t = at ?? _base;
    for (final ch in value.split('')) {
      service.handleKeyEvent(_char(ch), at: t);
      t = t.add(gap);
    }
    service.handleKeyEvent(terminator?.call() ?? _enter(), at: t);
    return future;
  }

  group('BarcodeScannerService — wedge input', () {
    test('fast burst + Enter emits a scan flagged fromScanner', () async {
      final result = await feedWedge(_tataSalt);
      expect(result.normalized, _tataSalt);
      expect(result.raw, _tataSalt);
      expect(result.fromScanner, isTrue);
      expect(result.isDuplicate, isFalse);
      expect(service.lastScan, same(result));
      expect(service.status, ScannerStatus.ready);
    });

    test(
      'slow typing is flagged as manual input, not a scanner burst',
      () async {
        final result = await feedWedge(
          _tataSalt,
          gap: const Duration(milliseconds: 200),
        );
        expect(result.normalized, _tataSalt);
        expect(result.fromScanner, isFalse);
      },
    );

    test('Tab terminator works when configured', () async {
      await service.saveConfig(
        const ScannerConfig(terminator: ScannerTerminator.tab),
      );
      final result = await feedWedge(_tataSalt, terminator: _tab);
      expect(result.normalized, _tataSalt);
    });

    test('Enter does not complete a scan when Tab is the terminator', () async {
      await service.saveConfig(
        const ScannerConfig(terminator: ScannerTerminator.tab),
      );
      var t = _base;
      for (final ch in _tataSalt.split('')) {
        service.handleKeyEvent(_char(ch), at: t);
        t = t.add(const Duration(milliseconds: 10));
      }
      // Enter is not the terminator here: no scan, buffer kept.
      expect(service.handleKeyEvent(_enter(), at: t), isFalse);
      expect(service.lastScan, isNull);
      // Tab completes the same burst.
      final future = service.scans.first;
      service.handleKeyEvent(_tab(), at: t);
      final result = await future;
      expect(result.normalized, _tataSalt);
    });

    test('duplicate scan inside the window is flagged', () async {
      service.handleSubmitted(_tataSalt, at: _base);
      expect(service.lastScan!.isDuplicate, isFalse);
      service.handleSubmitted(
        _tataSalt,
        at: _base.add(const Duration(milliseconds: 500)),
      );
      expect(service.lastScan!.isDuplicate, isTrue);
      service.handleSubmitted(
        _tataSalt,
        at: _base.add(const Duration(milliseconds: 5000)),
      );
      expect(service.lastScan!.isDuplicate, isFalse);
    });

    test('prefix and suffix are stripped before lookup', () async {
      await service.saveConfig(const ScannerConfig(prefix: ']', suffix: ';'));
      final result = await feedWedge(']$_tataSalt;');
      expect(result.raw, _tataSalt);
      expect(result.normalized, _tataSalt);
    });

    test('max length is enforced', () async {
      await service.saveConfig(const ScannerConfig(maxLength: 5));
      final result = await feedWedge(_tataSalt);
      expect(result.raw, '89010');
      expect(result.raw.length, 5);
    });

    test('manual handleSubmitted works and is flagged manual', () {
      service.handleSubmitted(_tataSalt, at: _base);
      final scan = service.lastScan!;
      expect(scan.normalized, _tataSalt);
      expect(scan.fromScanner, isFalse);
    });

    test('Enter with an empty buffer completes nothing', () {
      expect(service.handleKeyEvent(_enter(), at: _base), isFalse);
      expect(service.lastScan, isNull);
    });

    test('no key events are processed while not listening', () {
      service.stopListening();
      expect(service.capturing, isFalse);
      expect(service.handleKeyEvent(_char('8'), at: _base), isFalse);
      expect(service.handleKeyEvent(_enter(), at: _base), isFalse);
      expect(service.lastScan, isNull);
    });
  });

  group('BarcodeScannerService — lookup', () {
    test('lookup of a seeded barcode finds Tata Salt', () async {
      service.handleSubmitted(_tataSalt, at: _base);
      final found = await service.lookupLast();
      expect(found, isNotNull);
      expect(found!.product.name, 'Tata Salt 1 kg');
      expect(found.barcode.barcode, _tataSalt);
      final events = await db.recentScanEvents();
      expect(events, hasLength(1));
      expect(events.first.result, 'found');
      expect(events.first.productId, found.product.id);
    });

    test('unknown barcode lookup returns null and records unknown', () async {
      service.handleSubmitted('1234567890123', at: _base);
      expect(await service.lookupLast(), isNull);
      final events = await db.recentScanEvents();
      expect(events, hasLength(1));
      expect(events.first.result, 'unknown');
      expect(events.first.productId, isNull);
    });

    test('lookupLast with no scan returns null', () async {
      expect(await service.lookupLast(), isNull);
    });
  });
}
