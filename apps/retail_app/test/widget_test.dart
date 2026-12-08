import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roventis_retail/app/providers.dart';
import 'package:roventis_retail/core/database/app_database.dart';
import 'package:roventis_retail/features/dashboard/dashboard_page.dart';
import 'package:roventis_retail/features/pos/pos_page.dart';

import 'test_setup.dart';

Future<AppDatabase> _seededDb() async {
  final db = AppDatabase.memory();
  await db.seedIfEmpty();
  return db;
}

void main() {
  ensureSqlite3ForTests();

  group('Phase 1 widgets', () {
    testWidgets('dashboard shows real inventory value from the database', (
      tester,
    ) async {
      final db = await _seededDb();
      addTearDown(db.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: const MaterialApp(home: DashboardPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Dashboard'), findsOneWidget);
      expect(find.text('INVENTORY VALUE'), findsOneWidget);
      // 12 demo products, inventory value = Σ opening stock × cost.
      expect(find.text('12 active products'), findsOneWidget);
      expect(find.text("TODAY'S SALES"), findsOneWidget);
      expect(find.text('DEMO DATA'), findsOneWidget);
    });

    testWidgets('POS shows demo products and adds one to the cart', (
      tester,
    ) async {
      final db = await _seededDb();
      addTearDown(db.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: const MaterialApp(home: PosPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Point of Sale'), findsOneWidget);
      // Products are alphabetical; Tata Salt sits below the fold, so
      // search for it first (also exercises the search path).
      // The search box is the first TextField: the POS page now also
      // has a barcode field (Phase 3).
      await tester.enterText(find.byType(TextField).first, 'Tata Salt');
      await tester.pumpAndSettle();
      expect(find.text('Tata Salt 1 kg'), findsOneWidget);

      await tester.tap(find.text('Tata Salt 1 kg'));
      await tester.pumpAndSettle();

      // The cart sits below the product grid in the mobile layout, so
      // scroll it into view before asserting on it.
      await tester.ensureVisible(find.text('Current bill'));
      await tester.pumpAndSettle();
      expect(find.text('Current bill'), findsOneWidget);
      // ₹28.00 unit price appears in the cart line.
      expect(find.textContaining('₹28.00'), findsWidgets);
    });

    testWidgets('POS checkout button opens the payment dialog', (tester) async {
      final db = await _seededDb();
      addTearDown(db.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: const MaterialApp(home: PosPage()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Tata Salt');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tata Salt 1 kg'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.textContaining('Charge'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Charge'));
      await tester.pumpAndSettle();

      // Phase 3: checkout is live — Charge opens the payment dialog,
      // not the old "Checkout arrives in Phase 3" placeholder.
      expect(find.text('Payment'), findsOneWidget);
      expect(find.text('Amount due'), findsOneWidget);
    });
  });
}
