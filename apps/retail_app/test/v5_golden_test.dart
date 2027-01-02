@OnPlatform({
  'windows': Skip('Goldens rendered on Linux; Windows font rendering differs.'),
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
import 'package:roventis_retail/features/reports/inventory_page.dart';
import 'package:roventis_retail/features/reports/reports_page.dart';
import 'test_setup.dart';

void main() {
  ensureSqlite3ForTests();
  setUpAll(() async {
    final inter = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/fonts/Inter-Variable.ttf'));
    await inter.load();
    try {
      final exeDir = File(Platform.resolvedExecutable).parent;
      for (final path in [
        '${exeDir.path}/../../material_fonts/MaterialIcons-Regular.otf',
        '${exeDir.path}/../../artifacts/material_fonts/MaterialIcons-Regular.otf',
      ]) {
        final icons = File(path);
        if (await icons.exists()) {
          final loader = FontLoader('MaterialIcons')
            ..addFont(icons.readAsBytes().then((b) => ByteData.view(b.buffer)));
          await loader.load();
          break;
        }
      }
    } catch (_) {}
  });

  Future<void> shot(
    WidgetTester tester,
    Widget page,
    String name,
    Size size,
  ) async {
    final db = AppDatabase.memory();
    addTearDown(db.close);
    await db.seedIfEmpty();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(theme: AppTheme.light, home: page),
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/$name.png'),
    );
  }

  testWidgets(
    'reports desktop',
    (t) => shot(
      t,
      const ReportsPage(),
      'v5-reports-desktop',
      const Size(1280, 900),
    ),
  );
  testWidgets(
    'reports phone',
    (t) =>
        shot(t, const ReportsPage(), 'v5-reports-phone', const Size(390, 844)),
  );
  testWidgets(
    'inventory desktop',
    (t) => shot(
      t,
      const InventoryPage(),
      'v5-inventory-desktop',
      const Size(1280, 900),
    ),
  );
}
