import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../database/app_database.dart';
import 'data_directory.dart';

/// Thrown when a backup cannot be created, validated, or restored.
/// The message is user-facing.
class BackupException implements Exception {
  BackupException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// What a backup contains, as recorded in its `manifest.json`.
class BackupInfo {
  BackupInfo({
    required this.folderName,
    required this.appVersion,
    required this.schemaVersion,
    required this.createdAtUtc,
    required this.productCount,
    required this.saleCount,
    required this.hasImages,
  });

  factory BackupInfo.fromJson(String folderName, Map<String, dynamic> json) {
    String stringField(String key) {
      final value = json[key];
      if (value is! String) {
        throw const FormatException('manifest field is not a string');
      }
      return value;
    }

    int intField(String key) {
      final value = json[key];
      if (value is! int) {
        throw const FormatException('manifest field is not an int');
      }
      return value;
    }

    bool boolField(String key) {
      final value = json[key];
      if (value is! bool) {
        throw const FormatException('manifest field is not a bool');
      }
      return value;
    }

    return BackupInfo(
      folderName: folderName,
      appVersion: stringField('appVersion'),
      schemaVersion: intField('schemaVersion'),
      createdAtUtc: DateTime.parse(stringField('createdAtUtc')),
      productCount: intField('productCount'),
      saleCount: intField('saleCount'),
      hasImages: boolField('hasImages'),
    );
  }

  final String folderName;
  final String appVersion;
  final int schemaVersion;
  final DateTime createdAtUtc;
  final int productCount;
  final int saleCount;
  final bool hasImages;

  Map<String, dynamic> toJson() => {
    'appVersion': appVersion,
    'schemaVersion': schemaVersion,
    'createdAtUtc': createdAtUtc.toIso8601String(),
    'productCount': productCount,
    'saleCount': saleCount,
    'hasImages': hasImages,
    'databaseFileName': BackupService.databaseFileName,
  };
}

/// Database backup and restore for ROVENTIS RETAIL.
///
/// A backup is a folder under `<data>/backups/`:
///
/// ```text
/// backup-20261208-051800/
/// ├── manifest.json          (app version, schema, counts, timestamp)
/// ├── roventis_retail.db     (checkpointed SQLite file)
/// └── product_images/        (copied recursively, when present)
/// ```
///
/// The format is identical on Windows and Linux — same schema, same
/// SQLite file, same relative image paths — so a backup made on one OS
/// restores on the other. Restore always validates first
/// (`PRAGMA integrity_check` on a temporary copy, opened through the
/// normal `AppDatabase` path so an older-schema backup runs the usual
/// migration and a newer-schema backup is refused), never overwrites
/// without explicit confirmation, and always keeps a safety copy of
/// the data it replaces.
///
/// The service only moves files. The caller owns the live database
/// connection: create runs a WAL checkpoint on the live connection
/// first (so the copied file is complete), and restore must run while
/// the live connection is closed — see the Settings UI, which closes
/// the app database before restoring and then asks the user to restart.
/// Restoring under a live connection would corrupt on Windows (the
/// file is locked) and silently diverge on Linux (writes would go to
/// the replaced inode).
class BackupService {
  /// Current app version, kept in sync with `pubspec.yaml`.
  static const String appVersion = '0.3.0+1';

  /// Current schema version, kept in sync with
  /// `AppDatabase.schemaVersion`. Tested in `backup_service_test.dart`.
  static const int expectedSchemaVersion = 3;

  static const String manifestFileName = 'manifest.json';
  static const String databaseFileName = 'roventis_retail.db';

  /// Creates a backup of the live database and product images.
  ///
  /// Runs a WAL checkpoint on [db] first so the copied database file
  /// is complete, then copies the database and images into a new
  /// timestamped folder under `<data>/backups/`. The manifest is built
  /// from the copied files (not the live database) so it describes
  /// exactly what was stored.
  Future<Directory> createBackup({
    required AppDatabase db,
    required ResolvedDataDirectory dataDir,
    DateTime? now,
  }) async {
    final liveDb = dataDir.databaseFile();
    if (!await liveDb.exists()) {
      throw BackupException('No database file to back up yet.');
    }
    // Flush the WAL into the main file so the copy is self-contained.
    await db.customStatement('PRAGMA wal_checkpoint(TRUNCATE)');

    final backupsRoot = await _backupsDirectory(dataDir);
    final timestamp = now ?? DateTime.now().toUtc();
    final folder = await _uniqueDirectory(
      backupsRoot,
      'backup-${_formatTimestamp(timestamp)}',
    );
    await folder.create(recursive: true);
    try {
      await liveDb.copy(p.join(folder.path, databaseFileName));
      final liveImages = DataDirectory.imagesDirectory(dataDir.base);
      if (await liveImages.exists()) {
        await _copyDirectory(
          liveImages,
          Directory(p.join(folder.path, 'product_images')),
        );
      }
      final inspected = await _inspectDatabase(
        File(p.join(folder.path, databaseFileName)),
      );
      final hasImages = await Directory(
        p.join(folder.path, 'product_images'),
      ).exists();
      final info = BackupInfo(
        folderName: p.basename(folder.path),
        appVersion: appVersion,
        schemaVersion: inspected.schemaVersion,
        createdAtUtc: timestamp,
        productCount: inspected.productCount,
        saleCount: inspected.saleCount,
        hasImages: hasImages,
      );
      await File(
        p.join(folder.path, manifestFileName),
      ).writeAsString(jsonEncode(info.toJson()));
      return folder;
    } catch (e) {
      // A half-written backup must never look valid: remove it.
      if (await folder.exists()) {
        await folder.delete(recursive: true);
      }
      if (e is BackupException) rethrow;
      throw BackupException('Could not create backup: $e');
    }
  }

  /// Validates a backup folder and returns its manifest info.
  ///
  /// Requires a readable manifest and the database file, then opens a
  /// temporary copy through the normal `AppDatabase` path: integrity
  /// must check out, the schema must end up at the current version
  /// (older backups migrate as usual; newer ones are refused), and the
  /// recorded counts must match the database. Nothing in the backup
  /// folder is modified.
  Future<BackupInfo> validateBackup(Directory backupDir) async {
    final manifestFile = File(p.join(backupDir.path, manifestFileName));
    if (!await manifestFile.exists()) {
      throw BackupException(
        'Not a ROVENTIS RETAIL backup: no manifest.json in '
        '${backupDir.path}.',
      );
    }
    late final BackupInfo manifest;
    try {
      final decoded = jsonDecode(await manifestFile.readAsString());
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('manifest is not an object');
      }
      manifest = BackupInfo.fromJson(p.basename(backupDir.path), decoded);
    } catch (e) {
      throw BackupException(
        'Backup manifest is unreadable (${backupDir.path}): $e',
      );
    }
    final dbFile = File(p.join(backupDir.path, databaseFileName));
    if (!await dbFile.exists()) {
      throw BackupException(
        'Backup is incomplete: $databaseFileName is missing.',
      );
    }
    // Refuse backups from a newer app version before opening the
    // database: Drift does not reject a newer schema on open (its
    // upgrade path simply stamps the current version), so a newer
    // backup would be silently "downgraded" and its newer data
    // ignored. Older backups are fine — they migrate on open.
    if (manifest.schemaVersion > expectedSchemaVersion) {
      throw BackupException(
        'Backup was created by ROVENTIS RETAIL ${manifest.appVersion} '
        '(schema ${manifest.schemaVersion}), which is newer than this '
        'version ($appVersion, schema $expectedSchemaVersion). '
        'Update the app before restoring it.',
      );
    }
    final inspected = await _inspectDatabase(dbFile);
    if (inspected.schemaVersion != expectedSchemaVersion) {
      throw BackupException(
        'Backup schema version ${inspected.schemaVersion} is not the '
        'current version $expectedSchemaVersion.',
      );
    }
    if (inspected.productCount != manifest.productCount ||
        inspected.saleCount != manifest.saleCount) {
      throw BackupException(
        'Backup manifest does not match its database '
        '(products ${manifest.productCount} vs '
        '${inspected.productCount}, sales ${manifest.saleCount} vs '
        '${inspected.saleCount}).',
      );
    }
    return manifest;
  }

  /// Restores a backup over the live data.
  ///
  /// Throws unless [overwriteConfirmed] is true — the live database is
  /// never replaced silently. Validates first, then keeps a safety
  /// copy of the current data in `<data>/backups/pre-restore-<time>/`
  /// before replacing the database file and product images. The live
  /// database connection must already be closed by the caller (see the
  /// class doc comment). Returns the restored backup's manifest info.
  Future<BackupInfo> restoreBackup({
    required Directory backupDir,
    required ResolvedDataDirectory dataDir,
    required bool overwriteConfirmed,
  }) async {
    if (!overwriteConfirmed) {
      throw BackupException(
        'Restore needs your explicit confirmation before it replaces '
        'the current data.',
      );
    }
    final info = await validateBackup(backupDir);
    final liveDb = dataDir.databaseFile();
    final backupsRoot = await _backupsDirectory(dataDir);

    if (await liveDb.exists()) {
      // Keep a safety copy of what is being replaced, and checkpoint
      // any leftover WAL into the main file first so the copy is
      // complete even if the app was killed mid-write.
      final safety = await _uniqueDirectory(
        backupsRoot,
        'pre-restore-${_formatTimestamp(DateTime.now().toUtc())}',
      );
      await safety.create(recursive: true);
      try {
        await _checkpointFile(liveDb);
        await liveDb.copy(p.join(safety.path, databaseFileName));
        final liveImages = DataDirectory.imagesDirectory(dataDir.base);
        if (await liveImages.exists()) {
          await _copyDirectory(
            liveImages,
            Directory(p.join(safety.path, 'product_images')),
          );
        }
        // The safety copy is a real backup: give it a manifest so it
        // shows up in the backup list and can itself be restored.
        final inspected = await _inspectDatabase(
          File(p.join(safety.path, databaseFileName)),
        );
        final safetyInfo = BackupInfo(
          folderName: p.basename(safety.path),
          appVersion: appVersion,
          schemaVersion: inspected.schemaVersion,
          createdAtUtc: DateTime.now().toUtc(),
          productCount: inspected.productCount,
          saleCount: inspected.saleCount,
          hasImages: await Directory(
            p.join(safety.path, 'product_images'),
          ).exists(),
        );
        await File(
          p.join(safety.path, manifestFileName),
        ).writeAsString(jsonEncode(safetyInfo.toJson()));
      } catch (e) {
        if (await safety.exists()) {
          await safety.delete(recursive: true);
        }
        throw BackupException('Could not keep a safety copy: $e');
      }
    }

    // Replace the database. Any WAL sidecars belong to the old file
    // and are removed; the backup file was checkpointed when created,
    // so it needs none.
    for (final suffix in ['-wal', '-shm', '-journal']) {
      final sidecar = File('${liveDb.path}$suffix');
      if (await sidecar.exists()) {
        await sidecar.delete();
      }
    }
    await File(p.join(backupDir.path, databaseFileName)).copy(liveDb.path);

    final backupImages = Directory(p.join(backupDir.path, 'product_images'));
    final liveImages = DataDirectory.imagesDirectory(dataDir.base);
    if (await liveImages.exists()) {
      await liveImages.delete(recursive: true);
    }
    if (await backupImages.exists()) {
      await _copyDirectory(backupImages, liveImages);
    }
    return info;
  }

  /// Lists valid backups under `<data>/backups/`, newest first.
  ///
  /// Reads manifests only (no database is opened); folders with an
  /// unreadable manifest or a missing database file are skipped.
  /// Restoring still fully validates, so a listed backup is not a
  /// guarantee until `validateBackup` passes.
  Future<List<BackupInfo>> listBackups(ResolvedDataDirectory dataDir) async {
    final root = Directory(p.join(dataDir.base.path, 'backups'));
    if (!await root.exists()) return [];
    final found = <BackupInfo>[];
    await for (final entry in root.list()) {
      if (entry is! Directory) continue;
      try {
        final manifestFile = File(p.join(entry.path, manifestFileName));
        final dbFile = File(p.join(entry.path, databaseFileName));
        if (!await manifestFile.exists() || !await dbFile.exists()) {
          continue;
        }
        final decoded = jsonDecode(await manifestFile.readAsString());
        if (decoded is! Map<String, dynamic>) continue;
        found.add(BackupInfo.fromJson(p.basename(entry.path), decoded));
      } catch (_) {
        // Skip folders that are not readable backups.
        continue;
      }
    }
    found.sort((a, b) => b.createdAtUtc.compareTo(a.createdAtUtc));
    return found;
  }

  // -- helpers ---------------------------------------------------------------

  Future<Directory> _backupsDirectory(ResolvedDataDirectory dataDir) async {
    final dir = Directory(p.join(dataDir.base.path, 'backups'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  String _formatTimestamp(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}${two(t.month)}${two(t.day)}-'
        '${two(t.hour)}${two(t.minute)}${two(t.second)}';
  }

  /// A directory under [parent] named [name], with `-2`, `-3`, …
  /// appended when the name is already taken.
  Future<Directory> _uniqueDirectory(Directory parent, String name) async {
    var candidate = Directory(p.join(parent.path, name));
    var n = 2;
    while (await candidate.exists()) {
      candidate = Directory(p.join(parent.path, '$name-$n'));
      n++;
    }
    return candidate;
  }

  Future<void> _copyDirectory(Directory from, Directory to) async {
    await to.create(recursive: true);
    await for (final entry in from.list(recursive: false)) {
      final target = p.join(to.path, p.basename(entry.path));
      if (entry is File) {
        await entry.copy(target);
      } else if (entry is Directory) {
        await _copyDirectory(entry, Directory(target));
      }
    }
  }

  /// Opens [file] through the normal database path on a temporary copy
  /// (so the original is never modified or migrated) and reads its
  /// schema version and row counts after an integrity check.
  Future<_InspectedDatabase> _inspectDatabase(File file) async {
    final tempDir = await Directory.systemTemp.createTemp('rr-backup-check-');
    try {
      final tempFile = await file.copy(p.join(tempDir.path, databaseFileName));
      final db = AppDatabase.file(tempFile);
      try {
        final rows = await db.customSelect('PRAGMA integrity_check').get();
        for (final row in rows) {
          final result = row.read<String>('integrity_check');
          if (result != 'ok') {
            throw BackupException('Database integrity check failed: $result');
          }
        }
        final versionRow = await db
            .customSelect('PRAGMA user_version')
            .getSingle();
        final schemaVersion = versionRow.read<int>('user_version');
        final products = await db
            .customSelect('SELECT COUNT(*) AS c FROM products')
            .getSingle();
        final sales = await db
            .customSelect('SELECT COUNT(*) AS c FROM sales')
            .getSingle();
        return _InspectedDatabase(
          schemaVersion: schemaVersion,
          productCount: products.read<int>('c'),
          saleCount: sales.read<int>('c'),
        );
      } finally {
        await db.close();
      }
    } on BackupException {
      rethrow;
    } catch (e) {
      throw BackupException('Could not open the backup database: $e');
    } finally {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    }
  }

  /// Checkpoints [file]'s WAL (if any) into the main file via a
  /// throwaway connection. Used before copying the live database to a
  /// safety copy.
  Future<void> _checkpointFile(File file) async {
    final db = AppDatabase.file(file);
    try {
      await db.customStatement('PRAGMA wal_checkpoint(TRUNCATE)');
    } finally {
      await db.close();
    }
  }
}

class _InspectedDatabase {
  const _InspectedDatabase({
    required this.schemaVersion,
    required this.productCount,
    required this.saleCount,
  });

  final int schemaVersion;
  final int productCount;
  final int saleCount;
}
