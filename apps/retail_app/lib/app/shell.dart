import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'theme/tokens.dart';

class NavItem {
  final String path;
  final String label;
  final IconData icon;
  final String? phaseNote;

  const NavItem({
    required this.path,
    required this.label,
    required this.icon,
    this.phaseNote,
  });
}

const kNavItems = [
  NavItem(
    path: '/dashboard',
    label: 'Dashboard',
    icon: Icons.dashboard_outlined,
  ),
  NavItem(path: '/pos', label: 'POS', icon: Icons.point_of_sale_outlined),
  NavItem(
    path: '/products',
    label: 'Products',
    icon: Icons.inventory_2_outlined,
  ),
  NavItem(
    path: '/categories',
    label: 'Categories',
    icon: Icons.category_outlined,
  ),
  NavItem(
    path: '/brands',
    label: 'Brands',
    icon: Icons.branding_watermark_outlined,
  ),
  NavItem(path: '/barcodes', label: 'Barcodes', icon: Icons.qr_code_scanner),
  NavItem(path: '/tax', label: 'HSN & Tax', icon: Icons.receipt_outlined),
  NavItem(
    path: '/import-export',
    label: 'Import / Export',
    icon: Icons.import_export_outlined,
  ),
  NavItem(
    path: '/inventory',
    label: 'Inventory',
    icon: Icons.warehouse_outlined,
    phaseNote: 'Phase 4',
  ),
  NavItem(
    path: '/sales',
    label: 'Sales',
    icon: Icons.receipt_long_outlined,
    phaseNote: 'Phase 6',
  ),
  NavItem(
    path: '/reports',
    label: 'Reports',
    icon: Icons.bar_chart_outlined,
    phaseNote: 'Phase 7',
  ),
  NavItem(path: '/settings', label: 'Settings', icon: Icons.settings_outlined),
];

/// App shell: dark sidebar on desktop, collapsible rail on tablet,
/// bottom navigation on mobile. The child is the current route.
class AppShell extends StatelessWidget {
  final Widget child;
  const AppShell({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final location = GoRouterState.of(context).uri.path;

    if (width < AppBreakpoints.mobile) {
      // Bottom navigation holds 5 destinations; the rest live under More.
      const mobileItems = [
        NavItem(
          path: '/dashboard',
          label: 'Dashboard',
          icon: Icons.dashboard_outlined,
        ),
        NavItem(path: '/pos', label: 'POS', icon: Icons.point_of_sale_outlined),
        NavItem(
          path: '/products',
          label: 'Products',
          icon: Icons.inventory_2_outlined,
        ),
        NavItem(
          path: '/sales',
          label: 'Sales',
          icon: Icons.receipt_long_outlined,
        ),
        NavItem(path: '/more', label: 'More', icon: Icons.more_horiz),
      ];
      var index = mobileItems.indexWhere((i) => location == i.path);
      if (index < 0) {
        // Inventory, Reports, Settings and Onboarding all live under More.
        index = 4;
      }
      return Scaffold(
        body: child,
        bottomNavigationBar: NavigationBar(
          selectedIndex: index,
          onDestinationSelected: (i) => context.go(mobileItems[i].path),
          destinations: [
            for (final item in mobileItems)
              NavigationDestination(icon: Icon(item.icon), label: item.label),
          ],
        ),
      );
    }

    final currentIndex = kNavItems.indexWhere(
      (i) => location == i.path || location.startsWith('${i.path}/'),
    );
    final index = currentIndex < 0 ? 0 : currentIndex;

    final collapsed = width < AppBreakpoints.tablet;
    return Scaffold(
      body: Row(
        children: [
          Container(
            width: collapsed ? 72 : 248,
            color: AppColors.sidebarBg,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: AppColors.accent,
                          borderRadius: BorderRadius.circular(AppRadii.md),
                        ),
                        alignment: Alignment.center,
                        child: const Text(
                          'R',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 20,
                          ),
                        ),
                      ),
                      if (!collapsed) ...[
                        const SizedBox(width: AppSpacing.sm),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'ROVENTIS',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                  letterSpacing: 0.5,
                                ),
                              ),
                              Text(
                                'RETAIL  •  v0.2.0',
                                style: TextStyle(
                                  color: AppColors.sidebarText,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const Divider(color: Colors.white12, height: 1),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    children: [
                      for (var i = 0; i < kNavItems.length; i++)
                        _SidebarTile(
                          item: kNavItems[i],
                          selected: i == index,
                          collapsed: collapsed,
                          onTap: () => context.go(kNavItems[i].path),
                        ),
                    ],
                  ),
                ),
                if (!collapsed)
                  const Padding(
                    padding: EdgeInsets.all(AppSpacing.lg),
                    child: Text(
                      'Offline-first • INR • en-IN',
                      style: TextStyle(
                        color: AppColors.sidebarText,
                        fontSize: 11,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _SidebarTile extends StatelessWidget {
  final NavItem item;
  final bool selected;
  final bool collapsed;
  final VoidCallback onTap;

  const _SidebarTile({
    required this.item,
    required this.selected,
    required this.collapsed,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final content = Row(
      children: [
        Icon(
          item.icon,
          color: selected ? Colors.white : AppColors.sidebarText,
          size: 20,
        ),
        if (!collapsed) ...[
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              item.label,
              style: TextStyle(
                color: selected ? Colors.white : AppColors.sidebarText,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
          if (item.phaseNote != null)
            Text(
              item.phaseNote!,
              style: const TextStyle(
                color: AppColors.sidebarText,
                fontSize: 10,
              ),
            ),
        ],
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: selected
            ? AppColors.accent.withValues(alpha: 0.25)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadii.md),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadii.md),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: collapsed ? 0 : AppSpacing.md,
              vertical: AppSpacing.md,
            ),
            child: collapsed ? Center(child: content) : content,
          ),
        ),
      ),
    );
  }
}
