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
import 'package:roventis_retail/features/products/product_detail_page.dart';
import 'package:roventis_retail/features/products/product_form_page.dart';
import 'package:roventis_retail/features/products/products_page.dart';

import 'test_setup.dart';

/// Visual verification for the Phase 2 product catalog (same pattern as
/// the Phase 1 goldens: real Inter font + MaterialIcons, real seeded
/// database). These are test-rendered screenshots, not live Windows
/// desktop captures. Regenerate with
/// `flutter test --update-goldens test/phase2_products_golden_test.dart`.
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

  Widget wrap(AppDatabase db, Widget child, {bool dark = false}) {
    return ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        theme: dark ? AppTheme.dark : AppTheme.light,
        home: child,
      ),
    );
  }

  group('Phase 2 products goldens', () {
    testWidgets('products catalog — desktop 1280x800', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await setSurface(tester, const Size(1280, 800));
      await tester.pumpWidget(wrap(db, const ProductsPage()));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(ProductsPage),
        matchesGoldenFile('goldens/phase_2/products_catalog_desktop.png'),
      );
    });

    testWidgets('product form — desktop 1280x800', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await setSurface(tester, const Size(1280, 800));
      await tester.pumpWidget(wrap(db, const ProductFormPage()));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(ProductFormPage),
        matchesGoldenFile('goldens/phase_2/product_form_desktop.png'),
      );
    });

    testWidgets('product details — desktop 1280x800', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      final products = await db.getActiveProducts();
      await setSurface(tester, const Size(1280, 800));
      await tester.pumpWidget(
        wrap(db, ProductDetailPage(productId: products.first.id)),
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(ProductDetailPage),
        matchesGoldenFile('goldens/phase_2/product_details_desktop.png'),
      );
    });

    testWidgets('products catalog — dark theme 1280x800', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await setSurface(tester, const Size(1280, 800));
      await tester.pumpWidget(wrap(db, const ProductsPage(), dark: true));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(ProductsPage),
        matchesGoldenFile('goldens/phase_2/products_catalog_dark.png'),
      );
    });
  });
}
