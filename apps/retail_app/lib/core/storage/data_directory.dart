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
///    Works identically on Windows and Linux.
/// 2. **Portable layout** — the running executable sits inside
///    `<base>/.runtime/<version>/`. The data directory is then
///    `<base>/ROVENTIS-RETAIL-DATA`, so the app finds the same data even
///    when it is started directly instead of through the launcher.
/// 3. **Standard** — platform conventions:
///    - Windows: the platform documents directory, exactly as in
///      Phases 1–3. The database keeps its legacy flat path
///      `<documents>/roventis_retail.db` (see [databaseFile]) so an
///      existing Windows install never opens a fresh empty database.
///    - Linux: the XDG data home — `$XDG_DATA_HOME/roventis-retail`,
///      or `~/.local/share/roventis-retail` when `XDG_DATA_HOME` is
///      unset, empty, or relative. The database lives at
///      `<base>/database/roventis_retail.db`.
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
/// Exception: in standard mode on Windows the database is
/// `<data>/roventis_retail.db` (the Phase 1–3 location); the
/// `database/` subdirectory is still created but unused there.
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

  /// Folder name of the Linux standard data directory under the XDG
  /// data home (e.g. `~/.local/share/roventis-retail`).
  static const String linuxDataFolderName = 'roventis-retail';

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

  /// Path segments that suggest a cloud-synchronised folder, where
  /// SQLite locking can be unreliable (see [isLikelySyncedFolder]).
  /// Heuristic only — the user is warned, never blocked.
  static const List<String> syncedFolderMarkers = [
    'dropbox',
    'onedrive',
    'google drive',
    'googledrive',
    'nextcloud',
    'syncthing',
    'pcloud',
    'mega',
    'box sync',
    'icloud drive',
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

    // Standard mode. Windows keeps the documents directory (Phases 1–3);
    // Linux follows the XDG Base Directory specification.
    if (ctx.style == p.Style.windows) {
      final legacy =
          await (legacyDirectory ?? getApplicationDocumentsDirectory)();
      return ResolvedDataDirectory(
        legacy,
        DataDirectoryMode.standard,
        'platform documents directory',
      );
    }

    final xdgDataHome = env['XDG_DATA_HOME']?.trim();
    if (xdgDataHome != null &&
        xdgDataHome.isNotEmpty &&
        ctx.isAbsolute(xdgDataHome)) {
      return ResolvedDataDirectory(
        Directory(ctx.join(xdgDataHome, linuxDataFolderName)),
        DataDirectoryMode.standard,
        'XDG data home',
      );
    }
    final home = env['HOME']?.trim();
    if (home != null && home.isNotEmpty) {
      return ResolvedDataDirectory(
        Directory(ctx.join(home, '.local', 'share', linuxDataFolderName)),
        DataDirectoryMode.standard,
        'home data directory (~/.local/share)',
      );
    }
    // HOME is missing (only in tests or a broken environment): fall back
    // to the documents directory rather than inventing a location.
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
  ///
  /// Standard mode on Windows keeps the Phase 1–3 flat path
  /// `<base>/roventis_retail.db` so existing installs keep their data.
  /// Every other mode (portable, environment override, standard on
  /// Linux) uses `<base>/database/roventis_retail.db`.
  /// Pass the resolved [mode]; when [mode] is omitted the database
  /// subdirectory is used.
  static File databaseFile(
    Directory base, [
    p.Context? pathContext,
    DataDirectoryMode? mode,
  ]) {
    final ctx = pathContext ?? p.Context();
    if (mode == DataDirectoryMode.standard && ctx.style == p.Style.windows) {
      return File(ctx.join(base.path, databaseFileName));
    }
    return File(ctx.join(base.path, 'database', databaseFileName));
  }

  /// The product-images directory inside [base].
  static Directory imagesDirectory(Directory base, [p.Context? pathContext]) {
    final ctx = pathContext ?? p.Context();
    return Directory(ctx.join(base.path, imagesFolderName));
  }

  /// Best-effort check for a cloud-synchronised folder (Dropbox,
  /// OneDrive, Nextcloud, …) where SQLite locking can be unreliable.
  /// Matches whole path segments only, case-insensitively. Heuristic:
  /// a match warns the user; it never blocks startup or changes the
  /// data location.
  static bool isLikelySyncedFolder(String path, [p.Context? pathContext]) {
    final ctx = pathContext ?? p.Context();
    final segments = ctx
        .split(ctx.normalize(path))
        .map((s) => s.toLowerCase())
        .toSet();
    return syncedFolderMarkers.any(segments.contains);
  }
}

/// How the data directory was resolved.
enum DataDirectoryMode {
  /// `ROVENTIS_RETAIL_DATA_DIR` was set (portable launcher).
  environment,

  /// The executable lives in a `<base>/.runtime/<version>/` layout.
  portable,

  /// Platform standard location: documents on Windows, XDG data home
  /// on Linux (see [DataDirectory.resolve]).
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

  /// The SQLite database file for this resolved location, applying the
  /// legacy flat path for standard mode on Windows.
  File databaseFile([p.Context? pathContext]) =>
      DataDirectory.databaseFile(base, pathContext, mode);
}
