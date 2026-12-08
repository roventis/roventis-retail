// Goldens are rendered on Linux; Windows font rendering differs, so the
// pixel comparison fails even though the screens are correct. Linux CI
// covers all goldens. This file contains only golden tests, so the whole
// file is skipped on Windows.
@OnPlatform({
  'windows': Skip(
    'Goldens are rendered on Linux; Windows font rendering differs — Linux CI covers all goldens.',
  ),
})
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roventis_retail/app/providers.dart';
import 'package:roventis_retail/app/theme/app_theme.dart';
import 'package:roventis_retail/core/database/app_database.dart';
import 'package:roventis_retail/features/barcodes/barcodes_page.dart';
import 'package:roventis_retail/features/barcodes/scanner_field.dart';

import 'test_setup.dart';

/// Phase 2 golden tests for the barcode registry + scanner screen.
/// Same pattern as the Phase 1 goldens: real Inter font + MaterialIcons
/// + AppTheme.light, real seeded in-memory database. The scan in the
/// matched-scan golden is driven with fixed timestamps so the rendered
/// time is deterministic across runs. Regenerate with
/// `flutter test --update-goldens test/phase2_scanner_golden_test.dart`.
void main() {
  ensureSqlite3ForTests();

  setUpAll(() async {
    final inter = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/fonts/Inter-Variable.ttf'));
    await inter.load();
    try {
      final exeDir = File(Platform.resolvedExecutable).parent;
      final candidates = [
        '${exeDir.path}/../../material_fonts/MaterialIcons-Regular.otf',
        '${exeDir.path}/../../artifacts/material_fonts/MaterialIcons-Regular.otf',
      ];
      for (final path in candidates) {
        final icons = File(path);
        if (await icons.exists()) {
          final loader = FontLoader('MaterialIcons')
            ..addFont(icons.readAsBytes().then((b) => ByteData.view(b.buffer)));
          await loader.load();
          break;
        }
      }
    } catch (_) {
      // Icons stay as placeholders in the goldens only.
    }
  });

  Future<AppDatabase> seededDb() async {
    final db = AppDatabase.memory();
    await db.seedIfEmpty();
    return db;
  }

  Future<void> setSurface(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<ProviderContainer> pumpPage(
    WidgetTester tester,
    AppDatabase db,
  ) async {
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: AppTheme.light, home: const BarcodesPage()),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  group('Phase 2 scanner goldens', () {
    testWidgets('barcodes — desktop 1280x800', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await setSurface(tester, const Size(1280, 800));
      await pumpPage(tester, db);
      await expectLater(
        find.byType(BarcodesPage),
        matchesGoldenFile('goldens/phase_2/barcodes_desktop.png'),
      );
    });

    testWidgets('barcodes — matched scan 1280x800', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await setSurface(tester, const Size(1280, 800));
      final container = await pumpPage(tester, db);

      // Drive a real wedge burst (10 ms key gaps + Enter) at fixed
      // timestamps so the displayed scan time never changes.
      final service = container.read(scannerServiceProvider);
      service.startListening();
      final scanDone = service.scans.first;
      var at = DateTime.utc(2026, 12, 8, 10, 30, 0);
      for (final ch in '8901030895005'.split('')) {
        service.handleKeyEvent(
          KeyDownEvent(
            logicalKey: LogicalKeyboardKey.keyA,
            physicalKey: PhysicalKeyboardKey.keyA,
            timeStamp: Duration.zero,
            character: ch,
          ),
          at: at,
        );
        at = at.add(const Duration(milliseconds: 10));
      }
      service.handleKeyEvent(
        const KeyDownEvent(
          logicalKey: LogicalKeyboardKey.enter,
          physicalKey: PhysicalKeyboardKey.enter,
          timeStamp: Duration.zero,
        ),
        at: at,
      );
      await scanDone;
      await tester.pumpAndSettle();

      expect(find.text('Tata Salt 1 kg'), findsWidgets);
      expect(find.text('Found'), findsWidgets);
      await expectLater(
        find.byType(BarcodesPage),
        matchesGoldenFile('goldens/phase_2/barcodes_matched_scan.png'),
      );
    });
  });
}
