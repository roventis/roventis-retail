import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme/tokens.dart';
import '../../core/storage/data_directory.dart';
import '../../shared/widgets/app_widgets.dart';

/// Settings — Phase 1: store profile (read-only summary), theme, app info.
/// Tax profiles, printers, backup and sync land in their phases.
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
                  return Card(
                    child: ListTile(
                      leading: const Icon(Icons.folder_outlined),
                      title: Text('Data location (${resolved.modeLabel})'),
                      subtitle: Text(
                        '${resolved.base.path}\n'
                        'Your database, product images, backups and exports '
                        'live here. Back up this folder to keep your '
                        'business data safe.',
                      ),
                      isThreeLine: true,
                    ),
                  );
                },
              ),
              const SizedBox(height: AppSpacing.sectionGap),
              const Text('About', style: AppText.h2),
              const SizedBox(height: AppSpacing.md),
              const Card(
                child: ListTile(
                  leading: Icon(Icons.info_outline),
                  title: Text('ROVENTIS RETAIL 0.3.0'),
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
