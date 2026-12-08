import 'dart:ffi';

import 'package:sqlite3/src/ffi/load_library.dart' show OperatingSystem, open;

/// `flutter test` runs on the plain Dart VM, where the `sqlite3` package
/// looks for an unversioned `libsqlite3.so` that most Linux systems do not
/// ship (they ship versioned `libsqlite3.so.0`). The real app is unaffected:
/// `sqlite3_flutter_libs` bundles the library into the Flutter build on
/// Android, Windows and Linux.
///
/// This override points the test VM at the versioned system library. It
/// must run before any database is opened.
void ensureSqlite3ForTests() {
  open.overrideFor(OperatingSystem.linux, () {
    for (final name in ['libsqlite3.so.0', 'libsqlite3.so']) {
      try {
        return DynamicLibrary.open(name);
      } catch (_) {
        // Try the next candidate.
      }
    }
    // Re-throw with the original name if nothing worked.
    return DynamicLibrary.open('libsqlite3.so.0');
  });
}
