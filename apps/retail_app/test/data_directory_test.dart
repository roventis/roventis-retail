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
}
