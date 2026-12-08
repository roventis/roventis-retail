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
import 'package:roventis_retail/features/dashboard/dashboard_page.dart';
import 'package:roventis_retail/features/pos/pos_page.dart';

import 'test_setup.dart';

/// Visual verification for Phase 1 (no desktop toolchain on this VM, so
/// the running app could not be screenshotted directly). These goldens
/// render the real pages against the real seeded database at desktop and
/// phone sizes. Regenerate with `flutter test --update-goldens`.
void main() {
  ensureSqlite3ForTests();

  // Load the real bundled Inter font so goldens show real text instead of
  // flutter_test's default block glyphs (Ahem), and the Material icons
  // font from the Flutter SDK cache (best effort — missing it only leaves
  // icons as empty squares in the goldens, never in the real app).
  setUpAll(() async {
    final inter = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/fonts/Inter-Variable.ttf'));
    await inter.load();
    try {
      final exeDir = File(Platform.resolvedExecutable).parent;
      // The test runner is flutter_tester (engine/linux-x64) or the Dart
      // SDK binary — the icons font sits under cache/artifacts either way.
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

  group('Phase 1 goldens', () {
    testWidgets('dashboard — desktop 1280x800', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await setSurface(tester, const Size(1280, 800));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const DashboardPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(DashboardPage),
        matchesGoldenFile('goldens/dashboard_desktop.png'),
      );
    });

    testWidgets('POS — desktop 1280x800', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await setSurface(tester, const Size(1280, 800));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(theme: AppTheme.light, home: const PosPage()),
        ),
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(PosPage),
        matchesGoldenFile('goldens/pos_desktop.png'),
      );
    });

    testWidgets('dashboard — phone 390x844', (tester) async {
      final db = await seededDb();
      addTearDown(db.close);
      await setSurface(tester, const Size(390, 844));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const DashboardPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(DashboardPage),
        matchesGoldenFile('goldens/dashboard_phone.png'),
      );
    });
  });
}
