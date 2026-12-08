import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../features/barcodes/barcodes_page.dart';
import '../features/dashboard/dashboard_page.dart';
import '../features/import_export/import_export_page.dart';
import '../features/onboarding/onboarding_page.dart';
import '../features/pos/pos_page.dart';
import '../features/products/product_detail_page.dart';
import '../features/products/product_form_page.dart';
import '../features/products/products_page.dart';
import '../features/settings/settings_page.dart';
import '../features/taxonomy/brands_page.dart';
import '../features/taxonomy/categories_page.dart';
import '../features/taxonomy/tax_page.dart';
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
          builder: (context, state) => const ProductsPage(),
        ),
        GoRoute(
          path: '/products/new',
          builder: (context, state) => ProductFormPage(
            initialBarcode: state.uri.queryParameters['barcode'],
          ),
        ),
        GoRoute(
          path: '/products/:id',
          builder: (context, state) =>
              ProductDetailPage(productId: state.pathParameters['id']!),
        ),
        GoRoute(
          path: '/products/:id/edit',
          builder: (context, state) =>
              ProductFormPage(productId: state.pathParameters['id']!),
        ),
        GoRoute(
          path: '/categories',
          builder: (context, state) => const CategoriesPage(),
        ),
        GoRoute(
          path: '/brands',
          builder: (context, state) => const BrandsPage(),
        ),
        GoRoute(path: '/tax', builder: (context, state) => const TaxPage()),
        GoRoute(
          path: '/barcodes',
          builder: (context, state) => const BarcodesPage(),
        ),
        GoRoute(
          path: '/import-export',
          builder: (context, state) => const ImportExportPage(),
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
                  leading: const Icon(Icons.category_outlined),
                  title: const Text('Categories'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.go('/categories'),
                ),
                ListTile(
                  leading: const Icon(Icons.branding_watermark_outlined),
                  title: const Text('Brands'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.go('/brands'),
                ),
                ListTile(
                  leading: const Icon(Icons.qr_code_scanner),
                  title: const Text('Barcodes'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.go('/barcodes'),
                ),
                ListTile(
                  leading: const Icon(Icons.receipt_outlined),
                  title: const Text('HSN & Tax Profiles'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.go('/tax'),
                ),
                ListTile(
                  leading: const Icon(Icons.import_export_outlined),
                  title: const Text('Import / Export'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.go('/import-export'),
                ),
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
