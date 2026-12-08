import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'core/storage/data_directory.dart';
import 'core/storage/single_instance_guard.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final guard = await _acquireSingleInstanceGuard();
  if (guard == null) {
    // Another copy of the app already holds the data-directory lock.
    runApp(const _AlreadyRunningApp());
    return;
  }
  runApp(const ProviderScope(child: RetailApp()));
}

/// Acquires the single-instance lock on the resolved data directory.
///
/// Returns null when another instance already holds the lock. If the
/// data directory itself cannot be prepared, startup continues with a
/// disabled guard instead of a misleading "already running" message —
/// the database layer will surface the real error.
Future<SingleInstanceGuard?> _acquireSingleInstanceGuard() async {
  try {
    final resolved = await DataDirectory.resolve();
    await DataDirectory.ensureDirectories(resolved.base);
    return SingleInstanceGuard.tryAcquire(resolved.base);
  } catch (e) {
    // ignore: avoid_print
    print('ROVENTIS RETAIL single-instance guard unavailable: $e');
    return SingleInstanceGuard.disabled();
  }
}

/// Minimal screen shown when another instance of the app is already
/// running against the same business data.
class _AlreadyRunningApp extends StatelessWidget {
  const _AlreadyRunningApp();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ROVENTIS RETAIL',
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.warning_amber_outlined, size: 48),
                const SizedBox(height: 16),
                const Text(
                  'ROVENTIS RETAIL is already running',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Another copy of the app is already using this business '
                  'data. Close the other window first, then start the app '
                  'again.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: () => exit(0),
                  child: const Text('Close'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
