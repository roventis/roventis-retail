import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:roventis_retail/core/database/app_database.dart';
import 'package:roventis_retail/core/database/seed.dart';
import 'package:roventis_retail/core/storage/backup_service.dart';
import 'package:roventis_retail/core/storage/data_directory.dart';

import 'test_setup.dart';

void main() {
  ensureSqlite3ForTests();
  late Directory base;
  late ResolvedDataDirectory dataDir;
  late AppDatabase liveDb;

  setUp(() async {
    base = Directory.systemTemp.createTempSync('rr-backup-');
    dataDir = ResolvedDataDirectory(
      base,
      DataDirectoryMode.environment,
      'test',
    );
    await DataDirectory.ensureDirectories(base);
    liveDb = AppDatabase.file(dataDir.databaseFile());
    await seedDemoData(liveDb);
    // One product image, to prove images travel with the backup.
    final imageDir = Directory(
      '${DataDirectory.imagesDirectory(base).path}/some-product',
    );
    await imageDir.create(recursive: true);
    await File(
      '${imageDir.path}/photo.jpg',
    ).writeAsBytes([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]);
  });

  tearDown(() async {
    try {
      await liveDb.close();
    } catch (_) {
      // Already closed by the test under examination.
    }
    if (await base.exists()) {
      await base.delete(recursive: true);
    }
  });

  Future<int> count(AppDatabase db, String table) async {
    final row = await db
        .customSelect('SELECT COUNT(*) AS c FROM $table')
        .getSingle();
    return row.read<int>('c');
  }

  test('createBackup copies database and images, manifest matches', () async {
    final service = BackupService();
    final folder = await service.createBackup(
      db: liveDb,
      dataDir: dataDir,
      now: DateTime.utc(2026, 12, 8, 5, 30),
    );
    expect(folder.path, contains('backup-20261208-053000'));
    expect(await File('${folder.path}/roventis_retail.db').exists(), isTrue);
    expect(
      await File(
        '${folder.path}/product_images/some-product/photo.jpg',
      ).exists(),
      isTrue,
    );
    final manifest = BackupInfo.fromJson(
      'backup-20261208-053000',
      jsonDecode(await File('${folder.path}/manifest.json').readAsString())
          as Map<String, dynamic>,
    );
    expect(manifest.appVersion, BackupService.appVersion);
    expect(manifest.schemaVersion, liveDb.schemaVersion);
    expect(manifest.schemaVersion, BackupService.expectedSchemaVersion);
    expect(manifest.productCount, 12);
    expect(manifest.saleCount, 0);
    expect(manifest.hasImages, isTrue);
  });

  test('validateBackup accepts a backup created by createBackup', () async {
    final service = BackupService();
    final folder = await service.createBackup(db: liveDb, dataDir: dataDir);
    final info = await service.validateBackup(folder);
    expect(info.folderName, folder.path.split(Platform.pathSeparator).last);
    expect(info.productCount, 12);
    expect(info.saleCount, 0);
  });

  test('validateBackup rejects a folder without a manifest', () async {
    final service = BackupService();
    final empty = Directory('${base.path}/backups/empty');
    await empty.create(recursive: true);
    await expectLater(
      service.validateBackup(empty),
      throwsA(isA<BackupException>()),
    );
  });

  test('validateBackup rejects a corrupted database', () async {
    final service = BackupService();
    final folder = await service.createBackup(db: liveDb, dataDir: dataDir);
    final dbFile = File('${folder.path}/roventis_retail.db');
    final bytes = await dbFile.readAsBytes();
    await dbFile.writeAsBytes(bytes.sublist(0, bytes.length ~/ 2));
    await expectLater(
      service.validateBackup(folder),
      throwsA(isA<BackupException>()),
    );
  });

  test('validateBackup refuses a newer-schema backup', () async {
    final service = BackupService();
    final folder = await service.createBackup(db: liveDb, dataDir: dataDir);
    // Simulate a backup made by a future app version: the database
    // carries user_version 99 and the manifest records schema 99.
    final dbFile = File('${folder.path}/roventis_retail.db');
    final copy = AppDatabase.file(dbFile);
    try {
      await copy.customStatement('PRAGMA user_version = 99');
    } finally {
      await copy.close();
    }
    final manifestFile = File('${folder.path}/manifest.json');
    final manifest =
        jsonDecode(await manifestFile.readAsString()) as Map<String, dynamic>;
    manifest['schemaVersion'] = 99;
    manifest['appVersion'] = '9.9.9';
    await manifestFile.writeAsString(jsonEncode(manifest));
    await expectLater(
      service.validateBackup(folder),
      throwsA(isA<BackupException>()),
    );
  });

  test('createBackup throws when no database file exists', () async {
    final service = BackupService();
    final emptyBase = Directory.systemTemp.createTempSync('rr-backup-empty-');
    addTearDown(() => emptyBase.deleteSync(recursive: true));
    final emptyDir = ResolvedDataDirectory(
      emptyBase,
      DataDirectoryMode.environment,
      'test',
    );
    await DataDirectory.ensureDirectories(emptyBase);
    await expectLater(
      service.createBackup(db: liveDb, dataDir: emptyDir),
      throwsA(isA<BackupException>()),
    );
  });

  test('restoreBackup refuses without explicit confirmation', () async {
    final service = BackupService();
    final folder = await service.createBackup(db: liveDb, dataDir: dataDir);
    final before = await dataDir.databaseFile().readAsBytes();
    await expectLater(
      service.restoreBackup(
        backupDir: folder,
        dataDir: dataDir,
        overwriteConfirmed: false,
      ),
      throwsA(isA<BackupException>()),
    );
    final after = await dataDir.databaseFile().readAsBytes();
    expect(after, before);
  });

  test('restoreBackup replaces live data and keeps a safety copy', () async {
    final service = BackupService();
    final folder = await service.createBackup(db: liveDb, dataDir: dataDir);

    // Diverge the live data: delete every stock movement (child rows,
    // so no foreign-key violation) and one product image.
    final seededMovements = await count(liveDb, 'stock_movements');
    expect(seededMovements, greaterThan(0));
    await liveDb.delete(liveDb.stockMovements).go();
    await Directory(
      '${DataDirectory.imagesDirectory(base).path}/some-product',
    ).delete(recursive: true);
    expect(await count(liveDb, 'stock_movements'), 0);
    await liveDb.close();

    final info = await service.restoreBackup(
      backupDir: folder,
      dataDir: dataDir,
      overwriteConfirmed: true,
    );
    expect(info.productCount, 12);

    final restored = AppDatabase.file(dataDir.databaseFile());
    try {
      expect(await count(restored, 'products'), 12);
      expect(await count(restored, 'sales'), 0);
      expect(await count(restored, 'stock_movements'), seededMovements);
    } finally {
      await restored.close();
    }
    expect(
      await File(
        '${DataDirectory.imagesDirectory(base).path}/some-product/photo.jpg',
      ).exists(),
      isTrue,
    );

    final safety = await service.listBackups(dataDir);
    final safetyCopy = safety.firstWhere(
      (b) => b.folderName.startsWith('pre-restore-'),
    );
    final safetyDb = File(
      '${base.path}/backups/${safetyCopy.folderName}/roventis_retail.db',
    );
    expect(await safetyDb.exists(), isTrue);
    final safetyDbOpen = AppDatabase.file(safetyDb);
    try {
      expect(await count(safetyDbOpen, 'products'), 12);
      expect(await count(safetyDbOpen, 'stock_movements'), 0);
    } finally {
      await safetyDbOpen.close();
    }
  });

  test('listBackups returns newest first', () async {
    final service = BackupService();
    await service.createBackup(
      db: liveDb,
      dataDir: dataDir,
      now: DateTime.utc(2026, 12, 8, 5, 0),
    );
    await service.createBackup(
      db: liveDb,
      dataDir: dataDir,
      now: DateTime.utc(2026, 12, 8, 6, 0),
    );
    final listed = await service.listBackups(dataDir);
    expect(listed.length, 2);
    expect(listed[0].folderName, contains('20261208-060000'));
    expect(listed[1].folderName, contains('20261208-050000'));
  });
}
