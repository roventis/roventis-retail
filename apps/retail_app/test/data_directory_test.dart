import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:roventis_retail/core/storage/data_directory.dart';

void main() {
  final windows = p.Context(style: p.Style.windows);

  Directory tempLegacy() => Directory.systemTemp.createTempSync('rr-legacy-');

  test('environment override (absolute POSIX path) wins', () async {
    final legacy = tempLegacy();
    addTearDown(() => legacy.deleteSync(recursive: true));
    final resolved = await DataDirectory.resolve(
      environment: {DataDirectory.envVar: '/srv/shop/data'},
      executablePath: '/opt/app/roventis_retail',
      legacyDirectory: () async => legacy,
    );
    expect(resolved.base.path, '/srv/shop/data');
    expect(resolved.mode, DataDirectoryMode.environment);
    expect(resolved.modeLabel, 'Portable (launcher)');
  });

  test('environment override (absolute Windows path) wins', () async {
    final legacy = tempLegacy();
    addTearDown(() => legacy.deleteSync(recursive: true));
    final resolved = await DataDirectory.resolve(
      environment: {
        DataDirectory.envVar: r'D:\Shops\Main\ROVENTIS-RETAIL-DATA',
      },
      executablePath: r'C:\Shop\.runtime\0.3.0\ROVENTIS-RETAIL.exe',
      pathContext: windows,
      legacyDirectory: () async => legacy,
    );
    expect(resolved.base.path, r'D:\Shops\Main\ROVENTIS-RETAIL-DATA');
    expect(resolved.mode, DataDirectoryMode.environment);
  });

  test('empty environment override is ignored', () async {
    final legacy = tempLegacy();
    addTearDown(() => legacy.deleteSync(recursive: true));
    final resolved = await DataDirectory.resolve(
      environment: {DataDirectory.envVar: '   '},
      executablePath: '/opt/app/roventis_retail',
      legacyDirectory: () async => legacy,
    );
    expect(resolved.base.path, legacy.path);
    expect(resolved.mode, DataDirectoryMode.standard);
  });

  test(
    'relative environment override resolves against the working dir',
    () async {
      final legacy = tempLegacy();
      addTearDown(() => legacy.deleteSync(recursive: true));
      final resolved = await DataDirectory.resolve(
        environment: {DataDirectory.envVar: 'shop-data'},
        executablePath: '/opt/app/roventis_retail',
        legacyDirectory: () async => legacy,
      );
      expect(resolved.base.path, p.join(Directory.current.path, 'shop-data'));
      expect(resolved.mode, DataDirectoryMode.environment);
    },
  );

  test('portable layout is detected (Windows paths)', () async {
    final legacy = tempLegacy();
    addTearDown(() => legacy.deleteSync(recursive: true));
    final resolved = await DataDirectory.resolve(
      environment: {},
      executablePath: r'C:\Shop\.runtime\0.3.0\ROVENTIS-RETAIL.exe',
      pathContext: windows,
      legacyDirectory: () async => legacy,
    );
    expect(resolved.base.path, r'C:\Shop\ROVENTIS-RETAIL-DATA');
    expect(resolved.mode, DataDirectoryMode.portable);
    expect(resolved.modeLabel, 'Portable');
  });

  test('portable layout is detected with forward slashes', () async {
    final legacy = tempLegacy();
    addTearDown(() => legacy.deleteSync(recursive: true));
    final resolved = await DataDirectory.resolve(
      environment: {},
      executablePath: 'C:/Shop/.runtime/0.3.0/ROVENTIS-RETAIL.exe',
      pathContext: windows,
      legacyDirectory: () async => legacy,
    );
    expect(resolved.base.path, r'C:\Shop\ROVENTIS-RETAIL-DATA');
    expect(resolved.mode, DataDirectoryMode.portable);
  });

  test('portable layout works for any version folder and UNC paths', () {
    expect(
      DataDirectory.portableBaseFor(
        r'\\SHOP-SERVER\apps\.runtime\0.4.0\ROVENTIS-RETAIL.exe',
        windows,
      ),
      r'\\SHOP-SERVER\apps\ROVENTIS-RETAIL-DATA',
    );
    expect(
      DataDirectory.portableBaseFor(
        r'D:\Retail\.runtime\0.4.0\roventis_retail.exe',
        windows,
      ),
      r'D:\Retail\ROVENTIS-RETAIL-DATA',
    );
  });

  test('non-portable executable falls back to the legacy directory', () async {
    final legacy = tempLegacy();
    addTearDown(() => legacy.deleteSync(recursive: true));
    for (final exe in [
      r'C:\Shop\ROVENTIS-RETAIL.exe',
      r'C:\Shop\.runtime\ROVENTIS-RETAIL.exe', // no version folder
      r'C:\Shop\runtime\0.3.0\ROVENTIS-RETAIL.exe', // not ".runtime"
      '/home/user/apps/roventis_retail',
    ]) {
      final resolved = await DataDirectory.resolve(
        environment: {},
        executablePath: exe,
        pathContext: windows,
        legacyDirectory: () async => legacy,
      );
      expect(resolved.mode, DataDirectoryMode.standard, reason: 'exe: $exe');
      expect(resolved.base.path, legacy.path);
    }
  });

  test('database file and images directory paths', () {
    final base = Directory('/srv/shop/data');
    expect(
      DataDirectory.databaseFile(base).path,
      '/srv/shop/data/database/roventis_retail.db',
    );
    expect(
      DataDirectory.imagesDirectory(base).path,
      '/srv/shop/data/product_images',
    );
    final winBase = Directory(r'C:\Shop\ROVENTIS-RETAIL-DATA');
    expect(
      DataDirectory.databaseFile(winBase, windows).path,
      r'C:\Shop\ROVENTIS-RETAIL-DATA\database\roventis_retail.db',
    );
  });

  test('ensureDirectories creates all subdirectories', () async {
    final base = Directory.systemTemp.createTempSync('rr-data-');
    addTearDown(() => base.deleteSync(recursive: true));
    await DataDirectory.ensureDirectories(base);
    for (final sub in DataDirectory.subdirectories) {
      expect(Directory(p.join(base.path, sub)).existsSync(), isTrue);
    }
    // Second call is a no-op for existing directories.
    await DataDirectory.ensureDirectories(base);
  });

  test(
    'standard mode on Windows keeps the legacy flat database path',
    () async {
      final legacy = tempLegacy();
      addTearDown(() => legacy.deleteSync(recursive: true));
      final resolved = await DataDirectory.resolve(
        environment: {},
        executablePath: r'C:\Shop\ROVENTIS-RETAIL.exe',
        pathContext: windows,
        legacyDirectory: () async => legacy,
      );
      expect(resolved.mode, DataDirectoryMode.standard);
      expect(resolved.base.path, legacy.path);
      // Phase 1–3 location: <documents>/roventis_retail.db, NOT
      // <documents>/database/roventis_retail.db.
      expect(
        resolved.databaseFile(windows).path,
        windows.join(legacy.path, 'roventis_retail.db'),
      );
      expect(
        DataDirectory.databaseFile(
          legacy,
          windows,
          DataDirectoryMode.standard,
        ).path,
        windows.join(legacy.path, 'roventis_retail.db'),
      );
    },
  );

  test('portable and environment modes use the database subdirectory', () {
    final base = Directory('/srv/shop/data');
    expect(
      DataDirectory.databaseFile(base, null, DataDirectoryMode.portable).path,
      '/srv/shop/data/database/roventis_retail.db',
    );
    expect(
      DataDirectory.databaseFile(
        base,
        null,
        DataDirectoryMode.environment,
      ).path,
      '/srv/shop/data/database/roventis_retail.db',
    );
    // No mode given: database subdirectory (previous behaviour).
    expect(
      DataDirectory.databaseFile(base).path,
      '/srv/shop/data/database/roventis_retail.db',
    );
  });

  test('standard mode on Linux uses the XDG data home', () async {
    final legacy = tempLegacy();
    addTearDown(() => legacy.deleteSync(recursive: true));
    final resolved = await DataDirectory.resolve(
      environment: {
        'XDG_DATA_HOME': '/home/praju/.local/share',
        'HOME': '/home/praju',
      },
      executablePath: '/home/praju/apps/roventis_retail',
      legacyDirectory: () async => legacy,
    );
    expect(resolved.mode, DataDirectoryMode.standard);
    expect(resolved.base.path, '/home/praju/.local/share/roventis-retail');
    expect(
      resolved.databaseFile().path,
      '/home/praju/.local/share/roventis-retail/database/roventis_retail.db',
    );
  });

  test('standard mode on Linux falls back to ~/.local/share', () async {
    final legacy = tempLegacy();
    addTearDown(() => legacy.deleteSync(recursive: true));
    final resolved = await DataDirectory.resolve(
      environment: {'HOME': '/home/praju'},
      executablePath: '/home/praju/apps/roventis_retail',
      legacyDirectory: () async => legacy,
    );
    expect(resolved.mode, DataDirectoryMode.standard);
    expect(resolved.base.path, '/home/praju/.local/share/roventis-retail');
  });

  test('relative or empty XDG_DATA_HOME is ignored on Linux', () async {
    final legacy = tempLegacy();
    addTearDown(() => legacy.deleteSync(recursive: true));
    for (final xdg in ['relative/path', '   ', '']) {
      final resolved = await DataDirectory.resolve(
        environment: {'XDG_DATA_HOME': xdg, 'HOME': '/home/praju'},
        executablePath: '/home/praju/apps/roventis_retail',
        legacyDirectory: () async => legacy,
      );
      expect(
        resolved.base.path,
        '/home/praju/.local/share/roventis-retail',
        reason: 'XDG_DATA_HOME: "$xdg"',
      );
    }
  });

  test(
    'Linux standard mode without HOME falls back to the legacy directory',
    () async {
      final legacy = tempLegacy();
      addTearDown(() => legacy.deleteSync(recursive: true));
      final resolved = await DataDirectory.resolve(
        environment: {},
        executablePath: '/home/praju/apps/roventis_retail',
        legacyDirectory: () async => legacy,
      );
      expect(resolved.mode, DataDirectoryMode.standard);
      expect(resolved.base.path, legacy.path);
    },
  );

  test('environment override wins on Linux', () async {
    final legacy = tempLegacy();
    addTearDown(() => legacy.deleteSync(recursive: true));
    final resolved = await DataDirectory.resolve(
      environment: {
        DataDirectory.envVar: '/media/usb/shop-data',
        'HOME': '/home/praju',
      },
      executablePath: '/home/praju/apps/roventis_retail',
      legacyDirectory: () async => legacy,
    );
    expect(resolved.base.path, '/media/usb/shop-data');
    expect(resolved.mode, DataDirectoryMode.environment);
  });

  test('portable layout is detected (POSIX paths)', () async {
    final legacy = tempLegacy();
    addTearDown(() => legacy.deleteSync(recursive: true));
    final resolved = await DataDirectory.resolve(
      environment: {'HOME': '/home/praju'},
      executablePath: '/home/praju/shop/.runtime/0.3.0/roventis_retail',
      legacyDirectory: () async => legacy,
    );
    expect(resolved.base.path, '/home/praju/shop/ROVENTIS-RETAIL-DATA');
    expect(resolved.mode, DataDirectoryMode.portable);
  });

  test('isLikelySyncedFolder detects cloud folders by segment', () {
    expect(
      DataDirectory.isLikelySyncedFolder('/home/praju/Dropbox/shop'),
      isTrue,
    );
    expect(
      DataDirectory.isLikelySyncedFolder(
        r'C:\Users\Praju\OneDrive\Shop',
        windows,
      ),
      isTrue,
    );
    expect(
      DataDirectory.isLikelySyncedFolder('/home/praju/Nextcloud/data'),
      isTrue,
    );
    expect(
      DataDirectory.isLikelySyncedFolder('/home/praju/shop-data'),
      isFalse,
    );
    expect(
      DataDirectory.isLikelySyncedFolder(
        '/home/praju/.local/share/roventis-retail',
      ),
      isFalse,
    );
  });
}
