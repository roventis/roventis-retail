import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roventis_retail/app/providers.dart';
import 'package:roventis_retail/app/theme/app_theme.dart';
import 'package:roventis_retail/core/database/app_database.dart';
import 'package:roventis_retail/features/barcodes/barcodes_page.dart';

import 'test_setup.dart';

const _tataSalt = '8901030895005';

Future<AppDatabase> _seededDb() async {
  final db = AppDatabase.memory();
  await db.seedIfEmpty();
  return db;
}

Future<void> _pumpPage(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: MaterialApp(theme: AppTheme.light, home: const BarcodesPage()),
    ),
  );
  await tester.pumpAndSettle();
}

/// Starts wedge capture, types [value] into the scanner field and
/// submits it (manual-entry path). Note: `sendKeyEvent(enter)` does NOT
/// trigger onSubmitted in tests (see EditableText docs) — the supported
/// way to submit in a test is `receiveAction(TextInputAction.done)`.
Future<void> _scan(WidgetTester tester, String value) async {
  await tester.tap(find.text('Start scanning'));
  await tester.pump();
  await tester.enterText(find.byKey(const Key('scanner-input')), value);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

/// Simulates a real HID wedge burst: one hardware key event per
/// character (fast, so the service flags it as a scanner burst) followed
/// by the Enter terminator. Exercises the Focus.onKeyEvent path in
/// ScannerCaptureField, not the manual submit path.
Future<void> _scanWedge(WidgetTester tester, String value) async {
  await tester.tap(find.text('Start scanning'));
  await tester.pump();
  await tester.tap(find.byKey(const Key('scanner-input')));
  await tester.pump();
  for (final ch in value.split('')) {
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA, character: ch);
  }
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pumpAndSettle();
}

void main() {
  ensureSqlite3ForTests();

  group('Barcodes page widgets', () {
    testWidgets('scanner panel renders with start button and registry', (
      tester,
    ) async {
      final db = await _seededDb();
      addTearDown(db.close);
      await _pumpPage(tester, db);

      expect(find.text('Barcode registry & scanner'), findsOneWidget);
      expect(find.text('Scanner test'), findsOneWidget);
      expect(find.text('Start scanning'), findsOneWidget);
      expect(find.text('Idle'), findsOneWidget);
      expect(find.text('Scanner settings'), findsOneWidget);
      expect(find.text('Barcode registry'), findsOneWidget);
      expect(find.text('12 barcodes'), findsOneWidget);
      expect(find.text('Scan history'), findsOneWidget);
      expect(find.text('No scans recorded yet.'), findsOneWidget);
    });

    testWidgets('typing a known barcode + Enter shows the matched product', (
      tester,
    ) async {
      final db = await _seededDb();
      addTearDown(db.close);
      await _pumpPage(tester, db);

      await _scan(tester, _tataSalt);

      expect(find.text('Last scan'), findsOneWidget);
      // 'Found' appears twice: the last-scan chip and the history row
      // for the recorded scan event.
      expect(find.text('Found'), findsWidgets);
      expect(find.text('Tata Salt 1 kg'), findsWidgets);
      expect(find.text('Manual entry'), findsOneWidget);
      expect(find.text('Open Details'), findsOneWidget);
    });

    testWidgets('wedge burst via hardware keys shows a scanner scan', (
      tester,
    ) async {
      final db = await _seededDb();
      addTearDown(db.close);
      await _pumpPage(tester, db);

      await _scanWedge(tester, _tataSalt);

      expect(find.text('Last scan'), findsOneWidget);
      // 'Found' appears twice: the last-scan chip and the history row.
      expect(find.text('Found'), findsWidgets);
      expect(find.text('Tata Salt 1 kg'), findsWidgets);
      expect(find.text('Scanner (fast wedge input)'), findsOneWidget);
      expect(find.text('Open Details'), findsOneWidget);
    });

    testWidgets('Open Details shows the product id', (tester) async {
      final db = await _seededDb();
      addTearDown(db.close);
      await _pumpPage(tester, db);

      await _scan(tester, _tataSalt);
      await tester.ensureVisible(find.text('Open Details'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open Details'));
      await tester.pumpAndSettle();

      expect(find.text('Product ID'), findsOneWidget);
      expect(find.textContaining('Tata Salt'), findsWidgets);
    });

    testWidgets('unknown barcode shows the not-registered card', (
      tester,
    ) async {
      final db = await _seededDb();
      addTearDown(db.close);
      await _pumpPage(tester, db);

      await _scan(tester, '1234567890123');

      expect(find.text('Last scan'), findsOneWidget);
      expect(find.text('Not registered'), findsOneWidget);
      expect(
        find.text('This barcode is not registered in the catalog.'),
        findsOneWidget,
      );
      expect(find.text('Create Product'), findsOneWidget);
      expect(find.text('Open Details'), findsNothing);
    });

    testWidgets('Create Product shows the prefilled barcode dialog', (
      tester,
    ) async {
      final db = await _seededDb();
      addTearDown(db.close);
      await _pumpPage(tester, db);

      await _scan(tester, '1234567890123');
      await tester.ensureVisible(find.text('Create Product'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create Product'));
      await tester.pumpAndSettle();

      expect(find.text('Create product'), findsOneWidget);
      expect(find.text('1234567890123'), findsWidgets);
    });

    testWidgets('registry lists the seeded barcodes', (tester) async {
      final db = await _seededDb();
      addTearDown(db.close);
      await _pumpPage(tester, db);

      // Each barcode appears twice: the barcode column and the
      // normalized column hold the same value for EAN-13 codes.
      expect(find.text('8901030895005'), findsWidgets);
      expect(find.text('8901030895128'), findsWidgets);
      expect(find.text('8901030895890'), findsWidgets);
      expect(find.text('Tata Salt 1 kg'), findsOneWidget);
      expect(find.text('EAN-13'), findsWidgets);
      expect(find.text('Add barcode'), findsOneWidget);
    });

    testWidgets('stopping capture returns the field to idle', (tester) async {
      final db = await _seededDb();
      addTearDown(db.close);
      await _pumpPage(tester, db);

      await tester.tap(find.text('Start scanning'));
      await tester.pump();
      expect(find.text('Listening'), findsOneWidget);
      expect(find.text('Stop scanning'), findsOneWidget);

      await tester.tap(find.text('Stop scanning'));
      await tester.pump();
      expect(find.text('Idle'), findsOneWidget);
      expect(find.text('Start scanning'), findsOneWidget);
    });
  });
}
