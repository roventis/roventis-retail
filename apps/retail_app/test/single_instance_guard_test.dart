import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:roventis_retail/core/storage/single_instance_guard.dart';

void main() {
  test('second process cannot acquire the lock while it is held', () async {
    final dir = Directory.systemTemp.createTempSync('rr-guard-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final guard = SingleInstanceGuard.tryAcquire(dir);
    expect(guard, isNotNull);

    // A separate process must fail while this process holds the lock.
    // NOTE: Platform.executable is flutter_tester inside `flutter test`,
    // so the probe is run with `dart` from PATH instead.
    final held = await Process.run('dart', [
      'test/helpers/lock_probe.dart',
      dir.path,
    ], workingDirectory: Directory.current.path);
    expect(held.exitCode, 2);
    expect(held.stdout, contains('LOCKED'));

    guard!.release();

    // After release, a separate process can acquire it.
    final free = await Process.run('dart', [
      'test/helpers/lock_probe.dart',
      dir.path,
    ], workingDirectory: Directory.current.path);
    expect(free.exitCode, 0);
    expect(free.stdout, contains('ACQUIRED'));
  });

  test('lock file is created in the data directory', () async {
    final dir = Directory.systemTemp.createTempSync('rr-guard-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final guard = SingleInstanceGuard.tryAcquire(dir);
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
