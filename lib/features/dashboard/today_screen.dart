import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';

final todayProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
  ref.watch(salesVersionProvider);
  return Map<String, dynamic>.from(await ref.watch(apiProvider).get<Map>('dashboard'));
});

/// "Today": the day's sales as the one big number, then the facts a manager checks.
class TodayScreen extends ConsumerWidget {
  const TodayScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(todayProvider);
    final store = ref.watch(appProvider.select((s) => s.store!.info.name));

    return Scaffold(
      appBar: AppBar(
        title: Text(store),
        actions: [
          IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: () => ref.invalidate(todayProvider)),
        ],
      ),
      body: data.when(
        loading: () => const LoadingView(),
        error: (e, _) => MessageView.error(e, onRetry: () => ref.invalidate(todayProvider)),
        data: (d) => RefreshIndicator(
          onRefresh: () => ref.refresh(todayProvider.future),
          child: _TodayBody(data: d),
        ),
      ),
    );
  }
}

class _TodayBody extends ConsumerWidget {
  const _TodayBody({required this.data});

  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pos = Pos.of(context);
    final money = ref.watch(currencyProvider);
    final today = Map<String, dynamic>.from(data['today'] as Map? ?? {});
    final yesterday = Map<String, dynamic>.from(data['yesterday'] as Map? ?? {});
    final open = Map<String, dynamic>.from(data['open'] as Map? ?? {});
    final hours = [for (final h in (data['hours'] as List? ?? const [])) Map<String, dynamic>.from(h as Map)];
    final top = [for (final p in (data['top_products'] as List? ?? const [])) Map<String, dynamic>.from(p as Map)];
    final payments = [for (final p in (data['payments'] as List? ?? const [])) Map<String, dynamic>.from(p as Map)];
    final lowStock = toInt(data['low_stock']) ?? 0;

    final sales = toDouble(today['sales']);
    final before = toDouble(yesterday['sales']);
    final String comparison;
    if (before <= 0 && sales <= 0) {
      comparison = 'No sales yet today or yesterday';
    } else if (before <= 0) {
      comparison = 'No sales yesterday';
    } else {
      final change = ((sales - before) / before * 100).round();
      comparison = change == 0
          ? 'Same as yesterday (${money.format(before)})'
          : '${change > 0 ? '+' : ''}$change% vs yesterday (${money.format(before)})';
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
      children: [
        Text(DateFormat('EEEE, d MMMM').format(DateTime.now()), style: TextStyle(color: pos.muted, fontWeight: FontWeight.w500)),
        const SizedBox(height: 14),
        Text('Sales today', style: TextStyle(color: pos.muted)),
        const SizedBox(height: 4),
        Text(
          money.format(sales),
          style: TextStyle(fontSize: 40, height: 1, fontWeight: FontWeight.w700, letterSpacing: -0.8, color: pos.ink, fontFeatures: tabular),
        ),
        const SizedBox(height: 8),
        Text(comparison, style: TextStyle(color: pos.muted)),
        const SizedBox(height: 8),
        PanelSection(
          children: [
            ValueRow(label: 'Orders', value: '${toInt(today['orders']) ?? 0}'),
            ValueRow(label: 'Average sale', value: money.format(toDouble(today['average']))),
            ValueRow(
              label: 'Open orders',
              value: (toInt(open['count']) ?? 0) == 0 ? 'None' : '${open['count']} · ${money.format(toDouble(open['due']))} due',
            ),
            if (lowStock > 0) ValueRow(label: 'Low on stock', value: '$lowStock products', valueColor: pos.danger),
          ],
        ),
        if (hours.any((h) => toDouble(h['sales']) > 0)) ...[
          PanelSection(
            title: 'Sales by hour',
            padding: const EdgeInsets.fromLTRB(14, 18, 14, 12),
            children: [_HourBars(hours: hours, money: money)],
          ),
        ],
        if (top.isNotEmpty)
          PanelSection(
            title: 'Top products',
            children: [
              for (final p in top)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      Expanded(child: Text(p['name']?.toString() ?? '', style: const TextStyle(fontWeight: FontWeight.w600))),
                      Text('${_qty(toDouble(p['quantity']))} sold', style: TextStyle(color: pos.muted, fontFeatures: tabular)),
                      const SizedBox(width: 14),
                      SizedBox(
                        width: 84,
                        child: Text(money.format(toDouble(p['total'])), textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: tabular)),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        if (payments.isNotEmpty)
          PanelSection(
            title: 'Payments',
            children: [for (final p in payments) ValueRow(label: p['label']?.toString() ?? '', value: money.format(toDouble(p['total'])))],
          ),
        if (sales <= 0 && top.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 28),
            child: Text('Sales, top products and payments show here as orders come in.', textAlign: TextAlign.center, style: TextStyle(color: pos.muted)),
          ),
      ],
    );
  }

  static String _qty(double q) => q == q.roundToDouble() ? q.toStringAsFixed(0) : q.toStringAsFixed(2);
}

class _HourBars extends StatelessWidget {
  const _HourBars({required this.hours, required this.money});

  final List<Map<String, dynamic>> hours;
  final Currency money;

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final peak = hours.map((h) => toDouble(h['sales'])).fold<double>(0, (a, b) => b > a ? b : a);
    // The last hour the store sent is the store's current hour (its timezone, not the phone's).
    final current = hours.isEmpty ? -1 : (toInt(hours.last['hour']) ?? -1);

    return SizedBox(
      height: 132,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final h in hours)
            Expanded(
              child: Tooltip(
                message: '${_label(toInt(h['hour']) ?? 0)}: ${money.format(toDouble(h['sales']))}',
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Flexible(
                        child: FractionallySizedBox(
                          heightFactor: peak <= 0 ? 0.02 : (toDouble(h['sales']) / peak).clamp(0.02, 1.0),
                          child: Container(
                            decoration: BoxDecoration(
                              color: (toInt(h['hour']) ?? -1) == current ? pos.accent : Color.lerp(pos.panel, pos.ink, 0.28),
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(_short(toInt(h['hour']) ?? 0), style: TextStyle(fontSize: 11, color: pos.muted, fontFeatures: tabular)),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  static String _label(int hour) => DateFormat.j().format(DateTime(2000, 1, 1, hour));
  static String _short(int hour) => hour == 0 ? '12a' : hour < 12 ? '${hour}a' : hour == 12 ? '12p' : '${hour - 12}p';
}
