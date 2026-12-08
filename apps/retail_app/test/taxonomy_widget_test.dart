import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roventis_retail/app/providers.dart';
import 'package:roventis_retail/app/theme/app_theme.dart';
import 'package:roventis_retail/core/database/app_database.dart';
import 'package:roventis_retail/features/catalog/catalog_service.dart';
import 'package:roventis_retail/features/catalog/taxonomy_service.dart';
import 'package:roventis_retail/features/taxonomy/brands_page.dart';
import 'package:roventis_retail/features/taxonomy/categories_page.dart';
import 'package:roventis_retail/features/taxonomy/tax_page.dart';

import 'test_setup.dart';

/// Widget tests for the Phase 2 taxonomy UI (categories, brands, HSN &
/// tax profiles). Pages run against a seeded in-memory database; no real
/// database is touched.
void main() {
  ensureSqlite3ForTests();

  Future<AppDatabase> seededDb() async {
    final db = AppDatabase.memory();
    await db.seedIfEmpty();
    return db;
  }

  Future<void> pumpPage(
    WidgetTester tester,
    AppDatabase db,
    Widget page,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(theme: AppTheme.light, home: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('taxonomy widgets', () {
    testWidgets('categories render the seeded hierarchy', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpPage(tester, db, const CategoriesPage());

      for (final name in [
        'Grocery',
        'Beverages',
        'Personal Care',
        'Household',
      ]) {
        expect(find.text(name), findsOneWidget);
      }
      // Every demo category has seeded products behind it.
      expect(find.textContaining('products'), findsWidgets);
    });

    testWidgets('creating a category persists it', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpPage(tester, db, const CategoriesPage());

      await tester.tap(find.text('Add category'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Name'),
        'Snacks',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Description'),
        'Chips and biscuits',
      );
      await tester.tap(find.text('Create category'));
      await tester.pumpAndSettle();

      expect(find.text('Snacks'), findsOneWidget);
      final categories = await db.getAllCategories();
      expect(categories.any((c) => c.name == 'Snacks'), isTrue);
    });

    testWidgets('duplicate category name error is shown in the dialog', (
      tester,
    ) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpPage(tester, db, const CategoriesPage());

      await tester.tap(find.text('Add category'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Name'),
        'Grocery',
      );
      await tester.tap(find.text('Create category'));
      await tester.pumpAndSettle();

      expect(find.textContaining('already exists'), findsOneWidget);
      // The dialog stays open so the user can fix the name.
      expect(find.text('Add category'), findsWidgets);
    });

    testWidgets('circular parent cannot be chosen and the service rejects it', (
      tester,
    ) async {
      final db = await seededDb();
      addTearDown(db.close);
      final service = TaxonomyService(db);
      final parentId = await service.createCategory(name: 'Parent A');
      final childId = await service.createCategory(
        name: 'Child B',
        parentId: parentId,
      );
      await pumpPage(tester, db, const CategoriesPage());

      // The service rejects a cycle with a human-readable message.
      await expectLater(
        service.updateCategory(
          id: parentId,
          name: 'Parent A',
          parentId: childId,
        ),
        throwsA(
          isA<CatalogException>().having(
            (e) => e.message,
            'message',
            contains('circular'),
          ),
        ),
      );

      // The UI prevents the cycle from ever being chosen: open the edit
      // dialog for Parent A and check the parent dropdown options.
      final parentRow = find.ancestor(
        of: find.text('Parent A'),
        matching: find.byType(Row),
      );
      await tester.tap(
        find.descendant(
          of: parentRow,
          matching: find.byTooltip('Edit category'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<String?>));
      await tester.pumpAndSettle();
      // The open menu's items are the only DropdownMenuItem widgets in
      // the tree; the page behind the dialog has none.
      final menuItems = tester
          .widgetList<DropdownMenuItem<String?>>(
            find.byType(DropdownMenuItem<String?>),
          )
          .toList();
      final optionValues = menuItems.map((i) => i.value).toList();
      expect(optionValues, isNot(contains(parentId)));
      expect(optionValues, isNot(contains(childId)));
      expect(optionValues, contains(null)); // "No parent" stays available
    });

    testWidgets('archiving a category with products is blocked', (
      tester,
    ) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpPage(tester, db, const CategoriesPage());

      final groceryRow = find.ancestor(
        of: find.text('Grocery'),
        matching: find.byType(Row),
      );
      await tester.tap(
        find.descendant(
          of: groceryRow,
          matching: find.byTooltip('Archive category'),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('active product(s). Move or archive'),
        findsOneWidget,
      );
      final categories = await db.getAllCategories();
      expect(
        categories.firstWhere((c) => c.name == 'Grocery').isActive,
        isTrue,
      );
    });

    testWidgets('brand duplicate (case-insensitive) is rejected', (
      tester,
    ) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpPage(tester, db, const BrandsPage());

      expect(find.text('Tata'), findsOneWidget);
      await tester.tap(find.text('Add brand'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Brand name'),
        '  TATA ',
      );
      await tester.tap(find.text('Create brand'));
      await tester.pumpAndSettle();

      expect(find.textContaining('already exists'), findsOneWidget);
      final brands = await db.getAllBrands();
      expect(brands.where((b) => b.name == 'Tata').length, 1);
    });

    testWidgets('creating a brand persists it', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpPage(tester, db, const BrandsPage());

      await tester.tap(find.text('Add brand'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Brand name'),
        'NewBrand',
      );
      await tester.tap(find.text('Create brand'));
      await tester.pumpAndSettle();

      expect(find.text('NewBrand'), findsOneWidget);
      final brands = await db.getAllBrands();
      expect(brands.any((b) => b.name == 'NewBrand'), isTrue);
    });

    testWidgets('tax profile create and HSN create persist', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpPage(tester, db, const TaxPage());

      // Tax Profiles tab is shown first; the seeded profiles render.
      expect(find.text('GST 18%'), findsOneWidget);
      // Effective dates are date-only (2026-04-01 UTC in the seed) and
      // must display as 2026-04-01 in any device timezone.
      expect(find.text('2026-04-01'), findsWidgets);
      expect(find.text('2026-03-31'), findsNothing);
      expect(
        find.textContaining('Verify rates with a qualified tax professional'),
        findsOneWidget,
      );

      await tester.tap(find.text('Add tax profile'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Profile name'),
        'GST 28%',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Rate (%)'),
        '28',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'CGST (%)'),
        '14',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'SGST (%)'),
        '14',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'IGST (%)'),
        '28',
      );
      await tester.tap(find.text('Create tax profile'));
      await tester.pumpAndSettle();

      expect(find.text('GST 28%'), findsOneWidget);
      final profiles = await db.getAllTaxProfiles();
      final created = profiles.firstWhere((t) => t.name == 'GST 28%');
      expect(created.rateBps, 2800);
      expect(created.cgstBps, 1400);
      expect(created.sgstBps, 1400);
      expect(created.igstBps, 2800);

      // HSN tab.
      await tester.tap(find.text('HSN Classifications'));
      await tester.pumpAndSettle();
      expect(find.text('1006'), findsOneWidget);

      await tester.tap(find.text('Add HSN / SAC'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Code'),
        '9999',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Description'),
        'Test classification',
      );
      await tester.tap(find.text('Create HSN/SAC'));
      await tester.pumpAndSettle();

      expect(find.text('9999'), findsOneWidget);
      final hsn = await db.getAllHsn();
      expect(hsn.any((h) => h.code == '9999'), isTrue);
    });

    testWidgets('tax split validation error is shown in the dialog', (
      tester,
    ) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpPage(tester, db, const TaxPage());

      await tester.tap(find.text('Add tax profile'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Profile name'),
        'GST 99%',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Rate (%)'),
        '18',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'CGST (%)'),
        '5',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'SGST (%)'),
        '5',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'IGST (%)'),
        '18',
      );
      await tester.tap(find.text('Create tax profile'));
      await tester.pumpAndSettle();

      // Exact text: the dialog also has a longer caption containing the
      // same words, so textContaining would match twice.
      expect(
        find.text('CGST + SGST must equal the total rate.'),
        findsOneWidget,
      );
      final profiles = await db.getAllTaxProfiles();
      expect(profiles.any((t) => t.name == 'GST 99%'), isFalse);
    });
  });
}
