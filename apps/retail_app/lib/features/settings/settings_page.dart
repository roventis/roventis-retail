import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme/tokens.dart';
import '../../core/storage/backup_service.dart';
import '../../core/storage/data_directory.dart';
import '../../shared/widgets/app_widgets.dart';

/// Settings — Phase 1: store profile (read-only summary), theme, app info.
/// Backup & restore (cross-platform) added in 0.3.0+1. Tax profiles,
/// printers and sync land in their phases.
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(databaseProvider);
    final themeMode = ref.watch(themeModeProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Store', style: AppText.h2),
              const SizedBox(height: AppSpacing.md),
              FutureBuilder(
                future: db.getStore(),
                builder: (context, snap) {
                  if (!snap.hasData) {
                    return const LoadingState(message: 'Loading store…');
                  }
                  final store = snap.data!;
                  return Card(
                    child: ListTile(
                      leading: const Icon(Icons.store_outlined),
                      title: Text(store.name),
                      subtitle: Text(
                        [
                          if (store.address != null) store.address!,
                          if (store.phone != null) store.phone!,
                          'Currency: ${store.currency}',
                          if (store.gstin != null) 'GSTIN: ${store.gstin}',
                        ].join('\n'),
                      ),
                      isThreeLine: true,
                    ),
                  );
                },
              ),
              const SizedBox(height: AppSpacing.sectionGap),
              const Text('Payments', style: AppText.h2),
              const SizedBox(height: AppSpacing.md),
              _UpiIdSetting(db: db),
              const SizedBox(height: AppSpacing.sectionGap),
              const Text('Appearance', style: AppText.h2),
              const SizedBox(height: AppSpacing.md),
              Card(
                child: RadioGroup<ThemeMode>(
                  groupValue: themeMode,
                  onChanged: (v) {
                    if (v != null) {
                      ref.read(themeModeProvider.notifier).state = v;
                    }
                  },
                  child: Column(
                    children: [
                      for (final mode in ThemeMode.values)
                        RadioListTile<ThemeMode>(
                          title: Text(switch (mode) {
                            ThemeMode.system => 'System',
                            ThemeMode.light => 'Light',
                            ThemeMode.dark => 'Dark',
                          }),
                          value: mode,
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sectionGap),
              const Text('Data storage', style: AppText.h2),
              const SizedBox(height: AppSpacing.md),
              FutureBuilder(
                future: DataDirectory.resolve(),
                builder: (context, snap) {
                  if (!snap.hasData) {
                    return const LoadingState(
                      message: 'Loading data location…',
                    );
                  }
                  final resolved = snap.data!;
                  final synced = DataDirectory.isLikelySyncedFolder(
                    resolved.base.path,
                  );
                  final syncWarning = synced
                      ? '\nWarning: this folder looks cloud-synchronised. '
                            'SQLite locking can be unreliable there — prefer '
                            'a local folder.'
                      : '';
                  return Card(
                    child: ListTile(
                      leading: const Icon(Icons.folder_outlined),
                      title: Text('Data location (${resolved.modeLabel})'),
                      subtitle: Text(
                        '${resolved.base.path}\n'
                        'Your database, product images, backups and exports '
                        'live here. Use Backup & restore below, or copy '
                        'this folder to keep your business data safe.'
                        '$syncWarning',
                      ),
                      isThreeLine: true,
                    ),
                  );
                },
              ),
              const SizedBox(height: AppSpacing.sectionGap),
              const Text('Backup & restore', style: AppText.h2),
              const SizedBox(height: AppSpacing.md),
              const _BackupRestoreSection(),
              const SizedBox(height: AppSpacing.sectionGap),
              const Text('About', style: AppText.h2),
              const SizedBox(height: AppSpacing.md),
              const Card(
                child: ListTile(
                  leading: Icon(Icons.info_outline),
                  title: Text('ROVENTIS RETAIL 0.4.0'),
                  subtitle: Text(
                    'Free and open source. Offline-first POS, inventory and '
                    'business management by Roventis Technologies.\n'
                    'Phase 3: atomic POS checkout with GST billing, sales '
                    'history and daily sales dashboard. Inventory, printing, '
                    'reports, security and sync arrive in later phases.',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Backup & restore (cross-platform, 0.3.0+1).
///
/// A backup is a folder under `<data>/backups/` with the database,
/// product images and a manifest; the same folder restores on Windows
/// and on Linux. Restore validates the backup, keeps a safety copy of
/// the current data, and then needs an app restart — the database
/// connection is closed before the files are replaced (replacing them
/// under a live connection would corrupt on Windows and silently
/// diverge on Linux), so after a restore the app shows a restart
/// screen and nothing else touches the database.
class _BackupRestoreSection extends ConsumerStatefulWidget {
  const _BackupRestoreSection();

  @override
  ConsumerState<_BackupRestoreSection> createState() =>
      _BackupRestoreSectionState();
}

class _BackupRestoreSectionState extends ConsumerState<_BackupRestoreSection> {
  final _service = BackupService();
  List<BackupInfo>? _backups;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      final resolved = await DataDirectory.resolve();
      final listed = await _service.listBackups(resolved);
      if (mounted) setState(() => _backups = listed);
    } catch (_) {
      if (mounted) setState(() => _backups = []);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  static String _formatUtc(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} '
        '${two(t.hour)}:${two(t.minute)} UTC';
  }

  Future<void> _createBackup() async {
    setState(() => _busy = true);
    try {
      final resolved = await DataDirectory.resolve();
      final folder = await _service.createBackup(
        db: ref.read(databaseProvider),
        dataDir: resolved,
      );
      _showMessage('Backup saved: ${folder.path.split('/').last}');
      await _refresh();
    } on BackupException catch (e) {
      _showMessage(e.message);
    } catch (e) {
      _showMessage('Could not create backup: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restoreFromFolder() async {
    String? path;
    try {
      path = await FilePicker.platform.getDirectoryPath(
        dialogTitle: 'Choose a backup folder',
      );
    } catch (e) {
      _showMessage('Could not open the folder picker: $e');
      return;
    }
    if (path == null) return; // User cancelled.
    await _restoreFlow(Directory(path));
  }

  /// Validates, confirms, then restores [backupDir].
  Future<void> _restoreFlow(Directory backupDir) async {
    BackupInfo info;
    try {
      info = await _service.validateBackup(backupDir);
    } on BackupException catch (e) {
      _showMessage(e.message);
      return;
    } catch (e) {
      _showMessage('Could not read this backup: $e');
      return;
    }
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Restore this backup?'),
        content: Text(
          'Backup from ${_formatUtc(info.createdAtUtc)} '
          '(app ${info.appVersion}, schema ${info.schemaVersion}):\n'
          '${info.productCount} products · ${info.saleCount} sales'
          '${info.hasImages ? ' · with product images' : ''}.\n\n'
          'This replaces your current database and product images. '
          'A safety copy of your current data is kept in '
          'backups/pre-restore-… so you can undo it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    // From here the database must stay closed: replacing its files
    // under a live connection corrupts on Windows and diverges
    // silently on Linux. Validation already passed, so the remaining
    // failure window is small; on any error the restart screen still
    // appears, because restarting reopens whatever state the files
    // are in (original or restored, safety copy kept either way).
    setState(() => _busy = true);
    String? error;
    try {
      final resolved = await DataDirectory.resolve();
      await ref.read(databaseProvider).close();
      await _service.restoreBackup(
        backupDir: backupDir,
        dataDir: resolved,
        overwriteConfirmed: true,
      );
    } catch (e) {
      error = e is BackupException ? e.message : 'Restore failed: $e';
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text(
          error == null ? 'Backup restored' : 'Restore did not finish',
        ),
        content: Text(
          error == null
              ? 'Your data was replaced with the backup from '
                    '${_formatUtc(info.createdAtUtc)}.\n\n'
                    'Close the app and start it again to use the '
                    'restored data.'
              : '$error\n\nClose the app and start it again — the '
                    'app will reopen your data as it is now, and a '
                    'safety copy is kept in backups/pre-restore-…',
        ),
        actions: [
          FilledButton(
            onPressed: () => exit(0),
            child: const Text('Close app'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final backups = _backups;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Backups work on Windows and Linux — a backup made on '
              'one restores on the other. Restoring replaces your '
              'current data (a safety copy is kept) and needs an app '
              'restart afterwards.',
            ),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.sm,
              children: [
                FilledButton.icon(
                  onPressed: _busy ? null : _createBackup,
                  icon: const Icon(Icons.backup_outlined),
                  label: const Text('Create backup'),
                ),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _restoreFromFolder,
                  icon: const Icon(Icons.folder_open_outlined),
                  label: const Text('Restore from folder…'),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            if (backups == null)
              const LoadingState(message: 'Loading backups…')
            else if (backups.isEmpty)
              const Text('No backups yet.')
            else
              for (final backup in backups)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    backup.folderName.startsWith('pre-restore-')
                        ? Icons.history_outlined
                        : Icons.archive_outlined,
                  ),
                  title: Text(
                    backup.folderName.startsWith('pre-restore-')
                        ? 'Safety copy · ${_formatUtc(backup.createdAtUtc)}'
                        : 'Backup · ${_formatUtc(backup.createdAtUtc)}',
                  ),
                  subtitle: Text(
                    '${backup.productCount} products · '
                    '${backup.saleCount} sales · app ${backup.appVersion}',
                  ),
                  trailing: TextButton(
                    onPressed: _busy
                        ? null
                        : () async {
                            final resolved = await DataDirectory.resolve();
                            await _restoreFlow(
                              Directory(
                                '${resolved.base.path}/backups/'
                                '${backup.folderName}',
                              ),
                            );
                          },
                    child: const Text('Restore'),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

/// Store UPI ID for the checkout QR code. Manual confirmation only —
/// no gateway, no bank verification.
class _UpiIdSetting extends StatefulWidget {
  final dynamic db;
  const _UpiIdSetting({required this.db});
  @override
  State<_UpiIdSetting> createState() => _UpiIdSettingState();
}

class _UpiIdSettingState extends State<_UpiIdSetting> {
  final _ctrl = TextEditingController();
  bool _loaded = false;
  @override
  void initState() {
    super.initState();
    widget.db.getSetting('upi_id').then((v) {
      if (mounted) {
        setState(() {
          _ctrl.text = v ?? '';
          _loaded = true;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Store UPI ID (for checkout QR)', style: AppText.h3),
            const SizedBox(height: AppSpacing.xs),
            const Text(
              'Customers scan the QR in their UPI app; the cashier confirms manually. No gateway verification.',
              style: AppText.bodySmall,
            ),
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _ctrl,
                    enabled: _loaded,
                    decoration: const InputDecoration(
                      hintText: 'yourstore@upi',
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                FilledButton(
                  onPressed: _loaded
                      ? () async {
                          await widget.db.setSetting(
                            'upi_id',
                            _ctrl.text.trim(),
                          );
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('UPI ID saved')),
                            );
                          }
                        }
                      : null,
                  child: const Text('Save'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
