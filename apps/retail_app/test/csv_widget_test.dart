import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roventis_retail/app/providers.dart';
import 'package:roventis_retail/app/theme/app_theme.dart';
import 'package:roventis_retail/core/database/app_database.dart';
import 'package:roventis_retail/features/import_export/import_export_page.dart';

import 'test_setup.dart';

/// Widget tests for the Import/Export page. File picking is exercised
/// through the paste path (file_picker needs a platform channel); the
/// pick-file button itself is only checked for presence.
void main() {
  ensureSqlite3ForTests();

  Future<AppDatabase> seededDb() async {
    final db = AppDatabase.memory();
    await db.seedIfEmpty();
    return db;
  }

  Future<void> pumpPage(WidgetTester tester, AppDatabase db) async {
    // The page scrolls; give the wizard room so its buttons stay on-screen.
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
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

  Finder pasteField() => find.descendant(
    of: find.byKey(const Key('paste-field')),
    matching: find.byType(TextField),
  );

  const header =
      'name,sku,barcode,category,brand,description,unit,purchase_cost,'
      'selling_price,mrp,hsn,gst_profile,active';

  const mixedCsv =
      '$header\n'
      'Widget One,CSV-W-001,RRT-W-001,Grocery,Tata,,pcs,10.00,12.00,15.00,2501,GST 5%,1\n'
      'Widget Two,CSV-W-002,RRT-W-002,Grocery,Tata,,pcs,20.00,25.00,30.00,2501,GST 5%,1\n'
      'Bad Row,CSV-W-003,RRT-W-003,Grocery,Tata,,pcs,abc,12.00,15.00,2501,GST 5%,1';

  /// Drives the wizard from the file step to the preview step.
  Future<void> driveToPreview(WidgetTester tester, String csvText) async {
    await tester.enterText(pasteField(), csvText);
    await tester.ensureVisible(find.byKey(const Key('load-pasted-csv')));
    await tester.tap(find.byKey(const Key('load-pasted-csv')));
    await tester.pumpAndSettle();
    // Mapping step.
    expect(find.textContaining('data rows'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('continue-button')));
    await tester.tap(find.byKey(const Key('continue-button')));
    await tester.pumpAndSettle();
    // Validate step.
    await tester.ensureVisible(find.byKey(const Key('validate-button')));
    await tester.tap(find.byKey(const Key('validate-button')));
    await tester.pumpAndSettle();
  }

  group('ImportExportPage', () {
    testWidgets('wizard renders', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpPage(tester, db);

      expect(find.text('Import products (CSV)'), findsOneWidget);
      expect(find.text('Export (CSV)'), findsOneWidget);
      expect(find.byKey(const Key('pick-csv-file')), findsOneWidget);
      expect(find.byKey(const Key('download-template')), findsOneWidget);
      expect(find.byKey(const Key('load-pasted-csv')), findsOneWidget);
      for (final label in [
        'File',
        'Mapping',
        'Validate',
        'Preview',
        'Import',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
    });

    testWidgets('template button exists', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpPage(tester, db);
      expect(find.byKey(const Key('download-template')), findsOneWidget);
      expect(find.text('Download template'), findsOneWidget);
    });

    testWidgets('pasting a CSV shows preview with validation errors', (
      tester,
    ) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpPage(tester, db);

      await driveToPreview(tester, mixedCsv);

      // Preview summary chips.
      expect(find.text('3 rows'), findsOneWidget);
      expect(find.text('2 valid'), findsOneWidget);
      expect(find.text('1 invalid'), findsOneWidget);
      // Preview table shows the valid products.
      expect(find.text('Widget One'), findsWidgets);
      expect(find.text('Widget Two'), findsWidgets);
      // The row-level error list is visible in full, not behind a toast.
      expect(find.text('Row-level errors'), findsOneWidget);
      expect(find.textContaining('Row 4'), findsOneWidget);
      expect(
        find.textContaining('Purchase cost "abc" is not a valid amount.'),
        findsOneWidget,
      );
    });

    testWidgets('valid pasted CSV imports and shows the report', (
      tester,
    ) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpPage(tester, db);
      const validCsv =
          '$header\n'
          'Widget One,CSV-W-001,RRT-W-001,Grocery,Tata,,pcs,10.00,12.00,15.00,2501,GST 5%,1\n'
          'Widget Two,CSV-W-002,RRT-W-002,Grocery,Tata,,pcs,20.00,25.00,30.00,2501,GST 5%,1';
      await driveToPreview(tester, validCsv);
      expect(find.text('0 invalid'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('continue-button')));
      await tester.tap(find.byKey(const Key('continue-button')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('import-button')));
      await tester.tap(find.byKey(const Key('import-button')));
      await tester.pumpAndSettle();

      expect(find.text('2 imported'), findsOneWidget);
      expect(find.text('0 failed'), findsOneWidget);
      expect(find.text('Committed'), findsOneWidget);
      expect(await db.countProducts(), 14); // 12 seeded + 2 imported
    });

    testWidgets('export section renders', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpPage(tester, db);

      expect(find.byKey(const Key('export-entity-dropdown')), findsOneWidget);
      expect(find.byKey(const Key('export-scope-dropdown')), findsOneWidget);
      expect(find.byKey(const Key('export-button')), findsOneWidget);
      expect(find.text('Export CSV'), findsOneWidget);
      // The formula-injection escaping is documented on the page.
      expect(
        find.textContaining('spreadsheet formula injection'),
        findsOneWidget,
      );
      expect(find.text('Products'), findsWidgets);
    });
  });
}
