import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme/tokens.dart';
import '../../core/database/app_database.dart';
import '../../core/money/money.dart';
import '../../shared/widgets/app_widgets.dart';
import 'sale_detail_page.dart';
import 'sale_format.dart';

const _pageSize = 25;

/// Sales history: persisted sales, newest first, with invoice/customer
/// search, local-date filter and payment-method filter. Read-only —
/// no refund, cancellation or deletion in Phase 3.
class SalesHistoryPage extends ConsumerStatefulWidget {
  const SalesHistoryPage({super.key});

  @override
  ConsumerState<SalesHistoryPage> createState() => _SalesHistoryPageState();
}

class _SalesHistoryPageState extends ConsumerState<SalesHistoryPage> {
  final _searchController = TextEditingController();
  Timer? _debounce;
  String _query = '';
  DateTime? _from;
  DateTime? _to;
  String? _method;
  int _limit = _pageSize;

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      setState(() {
        _query = value;
        _limit = _pageSize;
      });
    });
  }

  Future<void> _pickDate({required bool isFrom}) async {
    final initial = isFrom ? _from : _to ?? _from ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked == null) return;
    setState(() {
      final day = DateTime(picked.year, picked.month, picked.day);
      if (isFrom) {
        _from = day;
        if (_to != null && _to!.isBefore(day)) _to = day;
      } else {
        _to = day;
        if (_from != null && _from!.isAfter(day)) _from = day;
      }
      _limit = _pageSize;
    });
  }

  void _openDetail(Sale sale) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => SaleDetailPage(saleId: sale.id)));
  }

  SalesHistoryFilter get _filter => SalesHistoryFilter(
    query: _query,
    from: _from,
    to: _to,
    method: _method,
    limit: _limit,
  );

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width >= AppBreakpoints.tablet;
    final data = ref.watch(salesHistoryProvider(_filter));

    return Scaffold(
      appBar: AppBar(title: const Text('Sales')),
      body: Padding(
        padding: EdgeInsets.all(
          isWide ? AppSpacing.pagePaddingDesktop : AppSpacing.pagePaddingMobile,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SearchField(
              controller: _searchController,
              hint: 'Search invoice number or customer',
              onChanged: _onSearchChanged,
            ),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                DropdownButtonHideUnderline(
                  child: DropdownButton<String?>(
                    value: _method,
                    items: const [
                      DropdownMenuItem(value: null, child: Text('All methods')),
                      DropdownMenuItem(value: 'cash', child: Text('Cash')),
                      DropdownMenuItem(value: 'upi', child: Text('UPI')),
                      DropdownMenuItem(value: 'card', child: Text('Card')),
                    ],
                    onChanged: (value) {
                      setState(() {
                        _method = value;
                        _limit = _pageSize;
                      });
                    },
                  ),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.calendar_today_outlined, size: 18),
                  label: Text(
                    _from == null
                        ? 'From date'
                        : 'From ${formatSaleDate(_from!.toUtc())}',
                  ),
                  onPressed: () => _pickDate(isFrom: true),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.calendar_today_outlined, size: 18),
                  label: Text(
                    _to == null
                        ? 'To date'
                        : 'To ${formatSaleDate(_to!.toUtc())}',
                  ),
                  onPressed: () => _pickDate(isFrom: false),
                ),
                if (_from != null || _to != null || _method != null)
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _from = null;
                        _to = null;
                        _method = null;
                        _limit = _pageSize;
                      });
                    },
                    child: const Text('Clear filters'),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Expanded(
              child: data.when(
                loading: () => const LoadingState(message: 'Loading sales…'),
                error: (e, _) => ErrorState(
                  message: 'Could not load sales.',
                  onRetry: () => ref.invalidate(salesHistoryProvider(_filter)),
                ),
                data: (page) {
                  if (page.items.isEmpty) {
                    return const EmptyState(
                      icon: Icons.receipt_long_outlined,
                      title: 'No sales found',
                      message:
                          'No sales match these filters. Complete a '
                          'sale in POS, or clear the filters to see all '
                          'recorded sales.',
                    );
                  }
                  return ListView.builder(
                    itemCount: page.items.length + 1,
                    itemBuilder: (context, index) {
                      if (index == page.items.length) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: AppSpacing.lg,
                          ),
                          child: Column(
                            children: [
                              Text(
                                '${page.total} sale${page.total == 1 ? '' : 's'} '
                                '${page.total == 1 ? 'matches' : 'match'} '
                                'these filters',
                                style: AppText.bodySmall,
                              ),
                              if (page.items.length < page.total) ...[
                                const SizedBox(height: AppSpacing.sm),
                                AppButton(
                                  label: 'Show more',
                                  kind: AppButtonKind.secondary,
                                  onPressed: () {
                                    setState(() => _limit += _pageSize);
                                  },
                                ),
                              ],
                            ],
                          ),
                        );
                      }
                      final sale = page.items[index];
                      final methods =
                          page.paymentMethods[sale.id] ?? const <String>[];
                      return Card(
                        child: ListTile(
                          leading: const Icon(Icons.receipt_outlined),
                          title: Text(sale.invoiceNumber, style: AppText.body),
                          subtitle: Text(
                            [
                              formatSaleDateTime(sale.createdAt),
                              if (sale.customerName != null) sale.customerName!,
                              if (methods.isNotEmpty)
                                methods.map(paymentMethodLabel).join(' + '),
                            ].join(' · '),
                            style: AppText.bodySmall,
                          ),
                          trailing: Text(
                            Money(sale.grandTotalPaise).format(),
                            style: AppText.body,
                          ),
                          onTap: () => _openDetail(sale),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
