import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roventis_retail/app/providers.dart';
import 'package:roventis_retail/app/theme/app_theme.dart';
import 'package:roventis_retail/core/database/app_database.dart';
import 'package:roventis_retail/features/products/product_detail_page.dart';
import 'package:roventis_retail/features/products/product_form_page.dart';
import 'package:roventis_retail/features/products/products_page.dart';

import 'test_setup.dart';

/// Widget tests for the Phase 2 product catalog UI, against a seeded
/// in-memory database. No real database is touched.
void main() {
  ensureSqlite3ForTests();

  Future<AppDatabase> seededDb() async {
    final db = AppDatabase.memory();
    await db.seedIfEmpty();
    return db;
  }

  Future<void> pumpCatalog(WidgetTester tester, AppDatabase db) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(theme: AppTheme.light, home: const ProductsPage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> enterLabeled(
    WidgetTester tester,
    String label,
    String value,
  ) async {
    await tester.enterText(find.widgetWithText(TextFormField, label), value);
  }

  group('Phase 2 products widgets', () {
    testWidgets('catalog renders the 12 demo products', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpCatalog(tester, db);

      expect(find.text('Products'), findsOneWidget);
      expect(find.text('Tata Salt 1 kg'), findsOneWidget);
      expect(find.text('Aashirvaad Atta 5 kg'), findsOneWidget);
      expect(find.text('Tata Gold Tea 250 g'), findsOneWidget);
      expect(find.text('12 products · Page 1 of 1'), findsOneWidget);
      expect(find.text('Total products'), findsOneWidget);
    });

    testWidgets('search filters the catalog (debounced)', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpCatalog(tester, db);

      await tester.enterText(find.byType(TextField).first, 'Tata');
      // Debounce is 300 ms — nothing changes before it fires.
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Aashirvaad Atta 5 kg'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      expect(find.text('Tata Salt 1 kg'), findsOneWidget);
      expect(find.text('Tata Gold Tea 250 g'), findsOneWidget);
      expect(find.text('Aashirvaad Atta 5 kg'), findsNothing);
      expect(find.text('2 products · Page 1 of 1'), findsOneWidget);
    });

    testWidgets('category filter narrows the catalog', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpCatalog(tester, db);

      await tester.tap(find.text('All categories'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Grocery').last);
      await tester.pumpAndSettle();

      expect(find.text('Tata Salt 1 kg'), findsOneWidget);
      expect(find.text('Sugar 1 kg'), findsOneWidget);
      expect(find.text('Maggi Noodles 12-Pack'), findsOneWidget);
      expect(find.text('Tata Gold Tea 250 g'), findsNothing);
      expect(find.text('7 products · Page 1 of 1'), findsOneWidget);
    });

    testWidgets('form shows inline validation errors', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpCatalog(tester, db);

      await tester.tap(find.text('Add Product'));
      await tester.pumpAndSettle();
      expect(find.byType(ProductFormPage), findsOneWidget);

      await tester.ensureVisible(find.text('Create product'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create product'));
      await tester.pumpAndSettle();

      expect(find.text('Product name cannot be empty.'), findsOneWidget);
      expect(find.text('SKU cannot be empty.'), findsOneWidget);
    });

    testWidgets('creating a product persists it', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpCatalog(tester, db);

      await tester.tap(find.text('Add Product'));
      await tester.pumpAndSettle();

      // The form is taller than the 800px viewport; use a tall surface
      // so every field and the save button are on screen.
      tester.view.physicalSize = const Size(1280, 2200);
      await tester.pumpAndSettle();

      await enterLabeled(tester, 'Product name *', 'Test Widget');
      await enterLabeled(tester, 'SKU *', 'TEST-WIDGET-1');
      await enterLabeled(tester, 'Purchase cost (₹) *', '10.00');
      await enterLabeled(tester, 'Selling price (₹) *', '15.00');
      await enterLabeled(tester, 'MRP (₹) *', '20.00');

      await tester.tap(find.text('Create product'));
      await tester.pumpAndSettle();

      // Back on the catalog with the new product visible.
      expect(find.byType(ProductsPage), findsOneWidget);
      expect(find.text('Test Widget'), findsOneWidget);
      expect(find.text('13 products · Page 1 of 1'), findsOneWidget);

      final found = await db.searchProducts('TEST-WIDGET-1');
      expect(found, hasLength(1));
      expect(found.first.sellingPricePaise, 1500);
      expect(found.first.purchaseCostPaise, 1000);
    });

    testWidgets('product details render with barcode and audit', (
      tester,
    ) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpCatalog(tester, db);

      // Name sort is A–Z, so the first row is Aashirvaad Atta 5 kg.
      // The actions column sits beyond the viewport in the horizontally
      // scrolling table, so scroll it into view before tapping.
      final viewButton = find
          .widgetWithIcon(IconButton, Icons.visibility_outlined)
          .first;
      await tester.ensureVisible(viewButton);
      await tester.pumpAndSettle();
      await tester.tap(viewButton);
      await tester.pumpAndSettle();

      expect(find.byType(ProductDetailPage), findsOneWidget);
      expect(find.text('Aashirvaad Atta 5 kg'), findsOneWidget);
      expect(find.text('AASH-ATTA-5KG'), findsOneWidget);
      expect(find.text('Barcodes'), findsOneWidget);
      expect(find.text('8901030895128'), findsOneWidget);
      expect(find.text('Audit history'), findsOneWidget);
    });

    testWidgets('archiving a product marks it archived', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpCatalog(tester, db);

      // First row in A–Z order is Aashirvaad Atta 5 kg. Use the
      // IconButton (not the bare metric-chip icon) and scroll the
      // actions column into view first.
      final archiveButton = find
          .widgetWithIcon(IconButton, Icons.archive_outlined)
          .first;
      await tester.ensureVisible(archiveButton);
      await tester.pumpAndSettle();
      await tester.tap(archiveButton);
      await tester.pumpAndSettle();
      expect(find.text('Archive product?'), findsOneWidget);

      await tester.tap(find.text('Archive').last);
      await tester.pumpAndSettle();

      // The status filter is "All", so the archived product stays in the
      // table — now with an Archived chip (the other "Archived" text is
      // the metric-chip label).
      expect(find.text('Aashirvaad Atta 5 kg'), findsOneWidget);
      expect(find.text('Archived'), findsNWidgets(2));
      expect(find.text('12 products · Page 1 of 1'), findsOneWidget);
      final archived = await db.countProducts(isActive: false);
      expect(archived, 1);
    });
  });
}
