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
import 'package:roventis_retail/features/import_export/import_export_page.dart';

import 'test_setup.dart';

/// Phase 2 golden tests for the Import/Export wizard (same pattern as the
/// Phase 1 goldens: real Inter font + MaterialIcons + AppTheme.light).
/// The wizard state is built from pasted CSV text, not real file picking.
/// Regenerate with `flutter test --update-goldens`.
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

  Finder pasteField() => find.descendant(
    of: find.byKey(const Key('paste-field')),
    matching: find.byType(TextField),
  );

  const header =
      'name,sku,barcode,category,brand,description,unit,purchase_cost,'
      'selling_price,mrp,hsn,gst_profile,active';

  Future<void> pumpPage(WidgetTester tester, AppDatabase db) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const ImportExportPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> loadCsv(WidgetTester tester, String csvText) async {
    await tester.enterText(pasteField(), csvText);
    await tester.ensureVisible(find.byKey(const Key('load-pasted-csv')));
    await tester.tap(find.byKey(const Key('load-pasted-csv')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('continue-button')));
    await tester.tap(find.byKey(const Key('continue-button')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('validate-button')));
    await tester.tap(find.byKey(const Key('validate-button')));
    await tester.pumpAndSettle();
  }

  group('Phase 2 CSV goldens', () {
    testWidgets('import wizard preview-with-errors — desktop 1280x800', (
      tester,
    ) async {
      final db = await seededDb();
      addTearDown(db.close);
      await setSurface(tester, const Size(1280, 800));
      await pumpPage(tester, db);
      const mixedCsv =
          '$header\n'
          'Widget One,CSV-W-001,RRT-W-001,Grocery,Tata,,pcs,10.00,12.00,15.00,2501,GST 5%,1\n'
          'Widget Two,CSV-W-002,RRT-W-002,Grocery,Tata,,pcs,20.00,25.00,30.00,2501,GST 5%,1\n'
          'Bad Row,CSV-W-003,RRT-W-003,Grocery,Tata,,pcs,abc,12.00,15.00,2501,GST 5%,1';
      await loadCsv(tester, mixedCsv);
      expect(find.text('1 invalid'), findsOneWidget);
      await expectLater(
        find.byType(ImportExportPage),
        matchesGoldenFile('goldens/phase_2/import_preview_errors_desktop.png'),
      );
    });

    testWidgets('import success report — desktop 1280x800', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await setSurface(tester, const Size(1280, 800));
      await pumpPage(tester, db);
      const validCsv =
          '$header\n'
          'Widget One,CSV-W-001,RRT-W-001,Grocery,Tata,,pcs,10.00,12.00,15.00,2501,GST 5%,1\n'
          'Widget Two,CSV-W-002,RRT-W-002,Grocery,Tata,,pcs,20.00,25.00,30.00,2501,GST 5%,1';
      await loadCsv(tester, validCsv);
      expect(find.text('0 invalid'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('continue-button')));
      await tester.tap(find.byKey(const Key('continue-button')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('import-button')));
      await tester.tap(find.byKey(const Key('import-button')));
      await tester.pumpAndSettle();
      expect(find.text('2 imported'), findsOneWidget);
      await expectLater(
        find.byType(ImportExportPage),
        matchesGoldenFile('goldens/phase_2/import_success_desktop.png'),
      );
    });
  });
}
