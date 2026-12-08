import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Resolves where ROVENTIS RETAIL keeps its business data.
///
/// This is the single place that decides the data location, so the
/// application can never silently switch between two databases:
///
/// 1. **Environment override** — `ROVENTIS_RETAIL_DATA_DIR` is set and
///    non-empty. Used by the portable launcher to point the app at
///    `ROVENTIS-RETAIL-DATA/` next to the portable EXE (or at the
///    `%LOCALAPPDATA%` fallback when the EXE lives in a read-only place).
/// 2. **Portable layout** — the running executable sits inside
///    `<base>/.runtime/<version>/`. The data directory is then
///    `<base>/ROVENTIS-RETAIL-DATA`, so the app finds the same data even
///    when it is started directly instead of through the launcher.
/// 3. **Standard** — the platform documents directory (the Phase 1–3
///    behaviour, unchanged). Existing installs keep working exactly as
///    before.
///
/// Layout inside the data directory (created by [ensureDirectories]):
///
/// ```text
/// <data>/
///   database/roventis_retail.db   (SQLite database + -wal/-shm sidecars)
///   product_images/               (product images, relative paths in DB)
///   backups/                      (reserved for backup/restore)
///   exports/                      (reserved for export output)
///   logs/                         (reserved for application logs)
/// ```
///
/// Nothing here ever deletes, resets, or migrates data. Moving an
/// existing database into the portable layout is a manual file copy —
/// see `docs/release/windows-portable-data-safety.md`.
class DataDirectory {
  /// Environment variable the portable launcher sets to the data dir.
  static const String envVar = 'ROVENTIS_RETAIL_DATA_DIR';

  /// Folder name of the portable data directory, beside the portable EXE.
  static const String dataFolderName = 'ROVENTIS-RETAIL-DATA';

  /// Folder name of the versioned runtime inside the portable layout.
  static const String runtimeFolderName = '.runtime';

  /// SQLite database file name.
  static const String databaseFileName = 'roventis_retail.db';

  /// Subdirectory for product images (same name as Phases 1–3, so
  /// relative image paths stored in the database keep working).
  static const String imagesFolderName = 'product_images';

  /// Subdirectories created under the data directory.
  static const List<String> subdirectories = [
    'database',
    imagesFolderName,
    'backups',
    'exports',
    'logs',
  ];

  /// Resolves the data directory.
  ///
  /// All parameters are injectable for tests; defaults read the real
  /// process environment, the real executable path, the platform path
  /// context, and the platform documents directory.
  static Future<ResolvedDataDirectory> resolve({
    Map<String, String>? environment,
    String? executablePath,
    p.Context? pathContext,
    Future<Directory> Function()? legacyDirectory,
  }) async {
    final ctx = pathContext ?? p.Context();
    final env = environment ?? Platform.environment;

    final override = env[envVar]?.trim();
    if (override != null && override.isNotEmpty) {
      final base = ctx.isAbsolute(override)
          ? ctx.normalize(override)
          : ctx.normalize(ctx.absolute(override));
      return ResolvedDataDirectory(
        Directory(base),
        DataDirectoryMode.environment,
        'environment variable $envVar',
      );
    }

    final exe = executablePath ?? Platform.resolvedExecutable;
    final portableBase = portableBaseFor(exe, ctx);
    if (portableBase != null) {
      return ResolvedDataDirectory(
        Directory(portableBase),
        DataDirectoryMode.portable,
        'portable layout next to the executable',
      );
    }

    final legacy =
        await (legacyDirectory ?? getApplicationDocumentsDirectory)();
    return ResolvedDataDirectory(
      legacy,
      DataDirectoryMode.standard,
      'platform documents directory',
    );
  }

  /// Returns the portable data directory for an executable path, or null
  /// when the executable is not inside a `<base>/.runtime/<version>/`
  /// layout. Pure path logic — no I/O — so it is unit-testable with a
  /// Windows path context on any host.
  static String? portableBaseFor(String executablePath, [p.Context? ctx]) {
    final c = ctx ?? p.Context();
    final exeDir = c.dirname(executablePath);
    final versionDir = exeDir;
    final runtimeDir = c.dirname(versionDir);
    final base = c.dirname(runtimeDir);
    if (c.basename(runtimeDir) != runtimeFolderName) return null;
    if (c.basename(versionDir).isEmpty) return null;
    if (base.isEmpty) return null;
    // normalize() also converts any '/' separators to the context's
    // separator, so 'C:/Shop/...' yields a clean 'C:\Shop\...' path.
    return c.normalize(c.join(base, dataFolderName));
  }

  /// Creates the data directory and its subdirectories (no-op for ones
  /// that already exist). Returns the base directory.
  static Future<Directory> ensureDirectories(
    Directory base, [
    p.Context? pathContext,
  ]) async {
    final ctx = pathContext ?? p.Context();
    for (final sub in subdirectories) {
      final dir = Directory(ctx.join(base.path, sub));
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
    }
    return base;
  }

  /// The SQLite database file inside [base].
  static File databaseFile(Directory base, [p.Context? pathContext]) {
    final ctx = pathContext ?? p.Context();
    return File(ctx.join(base.path, 'database', databaseFileName));
  }

  /// The product-images directory inside [base].
  static Directory imagesDirectory(Directory base, [p.Context? pathContext]) {
    final ctx = pathContext ?? p.Context();
    return Directory(ctx.join(base.path, imagesFolderName));
  }
}

/// How the data directory was resolved.
enum DataDirectoryMode {
  /// `ROVENTIS_RETAIL_DATA_DIR` was set (portable launcher).
  environment,

  /// The executable lives in a `<base>/.runtime/<version>/` layout.
  portable,

  /// The platform documents directory (Phase 1–3 behaviour).
  standard,
}

/// The result of [DataDirectory.resolve].
class ResolvedDataDirectory {
  const ResolvedDataDirectory(this.base, this.mode, this.sourceDescription);

  /// The base data directory (contains `database/`, `product_images/`, …).
  final Directory base;

  /// How [base] was chosen.
  final DataDirectoryMode mode;

  /// Human-readable explanation of where [base] came from.
  final String sourceDescription;

  /// Short label for display in Settings, e.g. "Portable".
  String get modeLabel => switch (mode) {
    DataDirectoryMode.environment => 'Portable (launcher)',
    DataDirectoryMode.portable => 'Portable',
    DataDirectoryMode.standard => 'Standard',
  };
}
