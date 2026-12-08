import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:roventis_retail/core/storage/single_instance_guard.dart';

void main() {
  test('second process cannot acquire the lock while it is held', () async {
    final dir = Directory.systemTemp.createTempSync('rr-guard-');
    final guard = SingleInstanceGuard.tryAcquire(dir);
    // Release the lock even if an expect below throws: on Windows a held
    // lock makes the temp-dir deletion fail too, which would mask the real
    // failure with a second error.
    addTearDown(() {
      guard?.release();
      try {
        dir.deleteSync(recursive: true);
      } on FileSystemException {
        // Best effort: a stale temp dir is harmless in CI.
      }
    });
    expect(guard, isNotNull);

    // A separate process must fail while this process holds the lock.
    // NOTE: Platform.executable is flutter_tester inside `flutter test`,
    // so the probe is run with `dart` from PATH instead.
    final held = await Process.run('dart', [
      'test/helpers/lock_probe.dart',
      dir.path,
    ], workingDirectory: Directory.current.path);
    expect(
      held.exitCode,
      2,
      reason:
          'probe exit=${held.exitCode} stdout=${held.stdout} stderr=${held.stderr}',
    );
    expect(held.stdout, contains('LOCKED'));

    guard!.release();

    // After release, a separate process can acquire it.
    final free = await Process.run('dart', [
      'test/helpers/lock_probe.dart',
      dir.path,
    ], workingDirectory: Directory.current.path);
    expect(
      free.exitCode,
      0,
      reason:
          'probe exit=${free.exitCode} stdout=${free.stdout} stderr=${free.stderr}',
    );
    expect(free.stdout, contains('ACQUIRED'));
  });

  test('lock file is created in the data directory', () async {
    final dir = Directory.systemTemp.createTempSync('rr-guard-');
    final guard = SingleInstanceGuard.tryAcquire(dir);
    addTearDown(() {
      guard?.release();
      try {
        dir.deleteSync(recursive: true);
      } on FileSystemException {
        // Best effort: a stale temp dir is harmless in CI.
      }
    });
    expect(guard, isNotNull);
    expect(File('${dir.path}/app.lock').existsSync(), isTrue);
    guard!.release();
  });

  test('disabled guard releases without error', () async {
    final guard = SingleInstanceGuard.disabled();
    guard.release();
    guard.release();
  });
}
