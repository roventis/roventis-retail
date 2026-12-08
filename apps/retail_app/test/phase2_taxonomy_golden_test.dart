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
import 'package:roventis_retail/features/taxonomy/brands_page.dart';
import 'package:roventis_retail/features/taxonomy/categories_page.dart';
import 'package:roventis_retail/features/taxonomy/tax_page.dart';

import 'test_setup.dart';

/// Visual verification for the Phase 2 taxonomy UI (same pattern as the
/// Phase 1 goldens: real Inter font + MaterialIcons + AppTheme.light).
/// These are test-rendered screenshots, not live Windows desktop captures.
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

  Future<void> pumpPage(
    WidgetTester tester,
    AppDatabase db,
    Widget page,
  ) async {
    await setSurface(tester, const Size(1280, 800));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(theme: AppTheme.light, home: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('Phase 2 taxonomy goldens', () {
    testWidgets('categories — desktop 1280x800', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpPage(tester, db, const CategoriesPage());
      await expectLater(
        find.byType(CategoriesPage),
        matchesGoldenFile('goldens/phase_2/categories_desktop.png'),
      );
    });

    testWidgets('brands — desktop 1280x800', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpPage(tester, db, const BrandsPage());
      await expectLater(
        find.byType(BrandsPage),
        matchesGoldenFile('goldens/phase_2/brands_desktop.png'),
      );
    });

    testWidgets('tax profiles — desktop 1280x800', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpPage(tester, db, const TaxPage());
      await expectLater(
        find.byType(TaxPage),
        matchesGoldenFile('goldens/phase_2/tax_profiles_desktop.png'),
      );
    });

    testWidgets('HSN classifications — desktop 1280x800', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await pumpPage(tester, db, const TaxPage());
      await tester.tap(find.text('HSN Classifications'));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(TaxPage),
        matchesGoldenFile('goldens/phase_2/hsn_desktop.png'),
      );
    });
  });
}
