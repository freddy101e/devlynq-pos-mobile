import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';

typedef _Range = ({String key, String label});

const _ranges = <_Range>[
  (key: 'today', label: 'Today'),
  (key: 'yesterday', label: 'Yesterday'),
  (key: 'week', label: 'This week'),
  (key: 'month', label: 'This month'),
];

(String, String) _bounds(String key) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final fmt = DateFormat('yyyy-MM-dd HH:mm:ss');
  final (start, end) = switch (key) {
    'yesterday' => (today.subtract(const Duration(days: 1)), today.subtract(const Duration(seconds: 1))),
    'week' => (today.subtract(Duration(days: today.weekday - 1)), today.add(const Duration(days: 1, seconds: -1))),
    'month' => (DateTime(now.year, now.month), today.add(const Duration(days: 1, seconds: -1))),
    _ => (today, today.add(const Duration(days: 1, seconds: -1))),
  };
  return (fmt.format(start), fmt.format(end));
}

/// Keyed by "range|basis", where basis is how sales are dated: 'created' (the
/// day the order was made, as before) or 'paid' (the day it was fully paid).
final _reportProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, key) async {
  final api = ref.watch(apiProvider);
  final session = ref.watch(appProvider.select((s) => s.session))!;
  final [range, basis] = key.contains('|') ? key.split('|') : [key, 'created'];
  final (start, end) = _bounds(range);
  final out = <String, dynamic>{};
  final jobs = <Future<void>>[];
  if (session.can('devlynq.reports.payment-types')) {
    jobs.add(api.post<Map>('reports/payment-types', {'startDate': start, 'endDate': end}).then((v) => out['payments'] = v));
  }
  if (session.can('devlynq.reports.sales')) {
    jobs.add(api.post<Map>('reports/sale-report', {'startDate': start, 'endDate': end, 'type': 'categories_report', 'date_basis': basis}).then((v) => out['categories'] = v));
  }
  if (session.can('devlynq.reports.low-stock')) {
    jobs.add(api.post<Object>('reports/low-stock', {'categories': [], 'units': []}).then((v) => out['low'] = v));
  }
  await Future.wait(jobs);
  return out;
});

/// Sales by category, payments and low stock for a period, by permission.
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  String _range = 'today';
  String _basis = 'created';

  String get _key => '$_range|$_basis';

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final money = ref.watch(currencyProvider);
    final data = ref.watch(_reportProvider(_key));
    final canSales = ref.watch(appProvider.select((s) => s.session))?.can('devlynq.reports.sales') ?? false;

    return Scaffold(
      appBar: AppBar(title: const Text('Reports')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [for (final r in _ranges) ButtonSegment(value: r.key, label: Text(r.label, maxLines: 1))],
                selected: {_range},
                onSelectionChanged: (v) => setState(() => _range = v.first),
              ),
            ),
          ),
          if (canSales)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 12, 8),
              child: Row(
                children: [
                  Text('Count sales by', style: TextStyle(color: pos.muted, fontWeight: FontWeight.w600)),
                  const Spacer(),
                  SegmentedButton<String>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(visualDensity: VisualDensity.compact),
                    segments: const [
                      ButtonSegment(value: 'created', label: Text('Order date')),
                      ButtonSegment(value: 'paid', label: Text('Payment date')),
                    ],
                    selected: {_basis},
                    onSelectionChanged: (v) => setState(() => _basis = v.first),
                  ),
                ],
              ),
            ),
          Expanded(
            child: data.when(
              loading: () => const LoadingView(),
              error: (e, _) => MessageView.error(e, onRetry: () => ref.invalidate(_reportProvider(_key))),
              data: (d) {
                final categories = _categoryTotals(d['categories']);
                final payments = (d['payments'] as Map?)?.cast<String, dynamic>();
                final low = _lowStock(d['low']);
                final salesTotal = categories.fold<double>(0, (s, c) => s + c.$3);
                return RefreshIndicator(
                  onRefresh: () => ref.refresh(_reportProvider(_key).future),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                    children: [
                      if (d.containsKey('categories')) ...[
                        Text('Sales', style: TextStyle(color: pos.muted, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 4),
                        Text(money.format(salesTotal), style: TextStyle(fontSize: 38, height: 1.05, fontWeight: FontWeight.w700, letterSpacing: -0.8, fontFeatures: tabular, color: pos.ink)),
                        if (categories.isNotEmpty)
                          PanelSection(
                            title: 'By category',
                            children: [
                              for (final c in categories)
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                  child: Row(
                                    children: [
                                      Sticker(categoryId: c.$1, label: c.$2, size: 26),
                                      const SizedBox(width: 12),
                                      Expanded(child: Text(c.$2, style: const TextStyle(fontWeight: FontWeight.w600))),
                                      Text('${c.$4.toStringAsFixed(c.$4 == c.$4.roundToDouble() ? 0 : 1)} sold', style: TextStyle(color: pos.muted, fontFeatures: tabular)),
                                      const SizedBox(width: 14),
                                      SizedBox(width: 86, child: Text(money.format(c.$3), textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: tabular))),
                                    ],
                                  ),
                                ),
                            ],
                          )
                        else
                          Padding(padding: const EdgeInsets.only(top: 12), child: Text('No sales in this period.', style: TextStyle(color: pos.muted))),
                      ],
                      if (payments != null)
                        PanelSection(
                          title: 'Payments',
                          children: [
                            for (final p in (payments['summary'] as List? ?? const []))
                              ValueRow(label: (p as Map)['label'].toString(), value: money.format(toDouble(p['total']))),
                            ValueRow(label: 'Total received', value: money.format(toDouble(payments['total'])), strong: true),
                          ],
                        ),
                      if (d.containsKey('low'))
                        PanelSection(
                          title: 'Low on stock',
                          children: low.isEmpty
                              ? [Padding(padding: const EdgeInsets.all(16), child: Text('Nothing is running low.', style: TextStyle(color: pos.muted)))]
                              : [for (final l in low) ValueRow(label: l.$1, value: l.$2, valueColor: pos.danger)],
                        ),
                      if (d.isEmpty)
                        const MessageView(icon: Icons.lock_outline, title: 'No reports for your role', body: 'A manager can give your role report access on the website.'),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// (category id, name, sales total, quantity), biggest first.
  static List<(int?, String, double, double)> _categoryTotals(Object? raw) {
    final result = (raw as Map?)?['result'] as List? ?? const [];
    final out = <(int?, String, double, double)>[];
    for (final c in result) {
      final products = ((c as Map)['products'] as List? ?? const []).cast<Map>();
      final total = products.fold<double>(0, (s, p) => s + toDouble(p['total_price']));
      final qty = products.fold<double>(0, (s, p) => s + toDouble(p['quantity']));
      if (total > 0 || qty > 0) out.add((toInt(c['id']), c['name'].toString(), total, qty));
    }
    out.sort((a, b) => b.$3.compareTo(a.$3));
    return out;
  }

  static List<(String, String)> _lowStock(Object? raw) {
    final list = raw is List ? raw : (raw is Map ? (raw['data'] as List? ?? const []) : const []);
    return [
      for (final item in list.cast<Map>())
        (
          '${(item['product'] as Map?)?['name'] ?? ''}${(item['unit'] as Map?)?['name'] == null ? '' : ' · ${(item['unit'] as Map)['name']}'}',
          '${toDouble(item['quantity']).toStringAsFixed(0)} left',
        ),
    ];
  }
}
