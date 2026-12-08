// Helper for single_instance_guard_test.dart: runs in a SEPARATE process
// so its lock request genuinely conflicts with the test process's lock
// (Dart file locks do not conflict within one process). Prints LOCKED
// and exits 2 when the lock is held elsewhere, ACQUIRED and exits 0
// when it can be acquired (it then holds the lock briefly and releases).
import 'dart:io';

import 'package:roventis_retail/core/storage/single_instance_guard.dart';

Future<void> main(List<String> args) async {
  try {
    final guard = SingleInstanceGuard.tryAcquire(Directory(args[0]));
    if (guard == null) {
      stdout.writeln('LOCKED');
      exit(2);
    }
    stdout.writeln('ACQUIRED');
    await Future<void>.delayed(const Duration(milliseconds: 500));
    guard.release();
    exit(0);
  } catch (e) {
    // A probe-internal failure (e.g. the lock file cannot be opened for a
    // reason other than contention) must not look like a lock result:
    // exit 3 with the error on stderr so the test can report it.
    stderr.writeln('PROBE_ERROR: $e');
    exit(3);
  }
}
