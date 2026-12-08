import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/theme/tokens.dart';
import '../../shared/widgets/app_widgets.dart';

class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final metrics = ref.watch(dashboardMetricsProvider);
    final isWide = MediaQuery.of(context).size.width >= AppBreakpoints.tablet;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Dashboard'),
        actions: [
          if (metrics.valueOrNull?.isDemo ?? false)
            const Padding(
              padding: EdgeInsets.only(right: AppSpacing.lg),
              child: StatusChip(label: 'DEMO DATA', color: AppColors.warning),
            ),
        ],
      ),
      body: metrics.when(
        loading: () => const LoadingState(message: 'Loading dashboard…'),
        error: (e, _) => ErrorState(
          message: 'Could not load dashboard data.',
          onRetry: () => ref.invalidate(dashboardMetricsProvider),
        ),
        data: (m) => SingleChildScrollView(
          padding: EdgeInsets.all(
            isWide
                ? AppSpacing.pagePaddingDesktop
                : AppSpacing.pagePaddingMobile,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (m.isDemo)
                Card(
                  color: AppColors.warning.withValues(alpha: 0.1),
                  // On phones a ListTile squeezes the text between the icon
                  // and the trailing button; stack it instead.
                  child: isWide
                      ? ListTile(
                          leading: const Icon(
                            Icons.info_outline,
                            color: AppColors.warning,
                          ),
                          title: const Text('Demonstration data'),
                          subtitle: const Text(
                            'These products and stock levels are sample data '
                            'seeded for Phase 1. Sales figures start in '
                            'Phase 3 — they are ₹0 today because no sale has '
                            'been recorded, not because data is missing.',
                          ),
                          trailing: TextButton(
                            onPressed: () => context.go('/onboarding'),
                            child: const Text('Set up my store'),
                          ),
                        )
                      : Padding(
                          padding: const EdgeInsets.all(AppSpacing.lg),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Row(
                                children: [
                                  Icon(
                                    Icons.info_outline,
                                    color: AppColors.warning,
                                  ),
                                  SizedBox(width: AppSpacing.sm),
                                  Text('Demonstration data', style: AppText.h3),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              const Text(
                                'These products and stock levels are sample '
                                'data seeded for Phase 1. Sales figures start '
                                'in Phase 3 — they are ₹0 today because no '
                                'sale has been recorded, not because data is '
                                'missing.',
                                style: AppText.body,
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton(
                                  onPressed: () => context.go('/onboarding'),
                                  child: const Text('Set up my store'),
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
              const SizedBox(height: AppSpacing.lg),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: isWide ? 4 : 2,
                  crossAxisSpacing: AppSpacing.cardGap,
                  mainAxisSpacing: AppSpacing.cardGap,
                  // Fixed height: aspect-ratio cards overflowed on phones
                  // (171px-wide cards at 1.35 gave ~127px for ~150px of
                  // content). 160px fits icon + value + 2-line subtitle.
                  mainAxisExtent: 160,
                ),
                itemCount: 4,
                itemBuilder: (context, index) => [
                  MetricCard(
                    label: "TODAY'S SALES",
                    value: m.todaySales.format(),
                    subtitle: 'Sales start in Phase 3',
                    icon: Icons.payments_outlined,
                    accentColor: AppColors.accent,
                  ),
                  MetricCard(
                    // Short label: 'TRANSACTIONS TODAY' broke mid-word on
                    // phone-width cards; the subtitle carries the detail.
                    label: 'TRANSACTIONS',
                    value: '${m.transactionsToday}',
                    subtitle: '${m.transactionsToday} bills',
                    icon: Icons.receipt_long_outlined,
                    accentColor: AppColors.accentTeal,
                  ),
                  MetricCard(
                    label: 'INVENTORY VALUE',
                    value: m.inventoryValue.format(),
                    subtitle: '${m.productCount} active products',
                    icon: Icons.inventory_2_outlined,
                    accentColor: AppColors.info,
                  ),
                  MetricCard(
                    label: 'LOW STOCK',
                    value: '${m.lowStockCount}',
                    subtitle: m.lowStockCount == 0
                        ? 'All products above reorder level'
                        : m.lowStockNames.take(3).join(', '),
                    icon: Icons.warning_amber_outlined,
                    accentColor: AppColors.warning,
                  ),
                ][index],
              ),
              const SizedBox(height: AppSpacing.sectionGap),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Inventory value by category',
                              style: AppText.h2,
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            const Text(
                              'From live stock ledger × purchase cost',
                              style: AppText.bodySmall,
                            ),
                            const SizedBox(height: AppSpacing.lg),
                            if (m.inventoryValueByCategory.isEmpty)
                              const EmptyState(
                                icon: Icons.inventory_outlined,
                                title: 'No inventory yet',
                                message:
                                    'Add products in Phase 2 to see them here.',
                              )
                            else
                              MiniBarChart(
                                values: m.inventoryValueByCategory.values
                                    .map((v) => v.paise.toDouble())
                                    .toList(),
                                labels: m.inventoryValueByCategory.keys
                                    .toList(),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (isWide) ...[
                    const SizedBox(width: AppSpacing.cardGap),
                    Expanded(
                      flex: 2,
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.lg),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Low stock', style: AppText.h2),
                              const SizedBox(height: AppSpacing.sm),
                              if (m.lowStockNames.isEmpty)
                                const Text(
                                  'Nothing below reorder level.',
                                  style: AppText.bodySmall,
                                )
                              else
                                for (final name in m.lowStockNames)
                                  ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: const Icon(
                                      Icons.warning_amber,
                                      color: AppColors.warning,
                                    ),
                                    title: Text(name, style: AppText.body),
                                    dense: true,
                                  ),
                              const SizedBox(height: AppSpacing.lg),
                              AppButton(
                                label: 'Open POS',
                                icon: Icons.point_of_sale,
                                onPressed: () => context.go('/pos'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
