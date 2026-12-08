import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../features/dashboard/dashboard_page.dart';
import '../features/onboarding/onboarding_page.dart';
import '../features/pos/pos_page.dart';
import '../features/settings/settings_page.dart';
import '../shared/widgets/app_widgets.dart';
import 'shell.dart';

final appRouter = GoRouter(
  initialLocation: '/dashboard',
  routes: [
    ShellRoute(
      builder: (context, state, child) => AppShell(child: child),
      routes: [
        GoRoute(
          path: '/dashboard',
          builder: (context, state) => const DashboardPage(),
        ),
        GoRoute(path: '/pos', builder: (context, state) => const PosPage()),
        GoRoute(
          path: '/onboarding',
          builder: (context, state) => const OnboardingPage(),
        ),
        GoRoute(
          path: '/settings',
          builder: (context, state) => const SettingsPage(),
        ),
        GoRoute(
          path: '/products',
          builder: (context, state) => const Scaffold(
            body: ComingSoonPage(
              title: 'Products',
              phase: 2,
              description:
                  'Product CRUD, categories, brands, variants, barcodes, '
                  'CSV import/export and product images arrive in Phase 2. '
                  'The demo products you see in POS are seeded sample data.',
            ),
          ),
        ),
        GoRoute(
          path: '/inventory',
          builder: (context, state) => const Scaffold(
            body: ComingSoonPage(
              title: 'Inventory',
              phase: 4,
              description:
                  'Stock ledger, adjustments, reorder alerts, purchase '
                  'orders and valuation arrive in Phase 4.',
            ),
          ),
        ),
        GoRoute(
          path: '/sales',
          builder: (context, state) => const Scaffold(
            body: ComingSoonPage(
              title: 'Sales',
              phase: 6,
              description:
                  'Sales history, refunds, returns and cash register '
                  'sessions arrive in Phase 6, after the Phase 3 checkout '
                  'engine records real sales.',
            ),
          ),
        ),
        GoRoute(
          path: '/reports',
          builder: (context, state) => const Scaffold(
            body: ComingSoonPage(
              title: 'Reports',
              phase: 7,
              description:
                  'Sales, profit, product, tax and inventory reports with '
                  'CSV/PDF export arrive in Phase 7.',
            ),
          ),
        ),
        GoRoute(
          path: '/more',
          builder: (context, state) => Scaffold(
            appBar: AppBar(title: const Text('More')),
            body: ListView(
              children: [
                ListTile(
                  leading: const Icon(Icons.warehouse_outlined),
                  title: const Text('Inventory'),
                  subtitle: const Text('Phase 4'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.go('/inventory'),
                ),
                ListTile(
                  leading: const Icon(Icons.bar_chart_outlined),
                  title: const Text('Reports'),
                  subtitle: const Text('Phase 7'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.go('/reports'),
                ),
                ListTile(
                  leading: const Icon(Icons.settings_outlined),
                  title: const Text('Settings'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.go('/settings'),
                ),
                ListTile(
                  leading: const Icon(Icons.store_outlined),
                  title: const Text('Set up my store'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.go('/onboarding'),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  ],
  errorBuilder: (context, state) => Scaffold(
    body: ErrorState(
      message: 'Page not found: ${state.uri.path}',
      onRetry: () => context.go('/dashboard'),
    ),
  ),
);
