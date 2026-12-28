import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';

/// "$100", "$1" or "25¢" for a bill or coin.
String denominationLabel(double value, Currency money) {
  if (value < 1) return '${(value * 100).round()}¢';
  final number = value == value.roundToDouble() ? value.toStringAsFixed(0) : value.toStringAsFixed(2);
  return money.position == 'after' ? '$number ${money.symbol}' : '${money.symbol}$number';
}

/// The total of a count, worked out in cents so 25¢ coins add up exactly.
double cashCountTotal(Map<double, int> quantities) {
  var cents = 0;
  quantities.forEach((value, quantity) => cents += (value * 100).round() * quantity);
  return cents / 100;
}

/// How many of each bill and coin the fields hold (empty = 0).
Map<double, int> countQuantities(Map<double, TextEditingController> fields) => {
  for (final e in fields.entries) e.key: int.tryParse(e.value.text) ?? 0,
};

/// What a count sends to the server: the rows counted, and their total for older servers.
Map<String, dynamic> countRequest(Map<double, int> quantities, String description) => {
  'counts': [
    for (final e in quantities.entries)
      if (e.value > 0) {'value': e.key, 'quantity': e.value},
  ],
  'amount': cashCountTotal(quantities),
  'description': description.trim(),
};

/// One row per bill and coin: the label, how many, and the row amount. Keys `count-<value>`.
class CashCountFields extends ConsumerWidget {
  const CashCountFields({super.key, required this.fields, required this.onChanged});

  final Map<double, TextEditingController> fields;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pos = Pos.of(context);
    final money = ref.watch(currencyProvider);
    final quantities = countQuantities(fields);
    final heading = TextStyle(color: pos.muted, fontSize: 12, fontWeight: FontWeight.w600);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            SizedBox(width: 64, child: Text('Bill / coin', style: heading)),
            const SizedBox(width: 12),
            Expanded(child: Text('How many', style: heading)),
            Text('Amount', style: heading),
          ],
        ),
        for (final d in fields.keys)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 64,
                  child: Text(denominationLabel(d, money), style: TextStyle(fontWeight: FontWeight.w700, color: pos.ink, fontFeatures: tabular)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    key: ValueKey('count-$d'),
                    controller: fields[d],
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(5)],
                    textInputAction: TextInputAction.next,
                    onChanged: (_) => onChanged(),
                    style: const TextStyle(fontFeatures: tabular, fontWeight: FontWeight.w600),
                    decoration: const InputDecoration(hintText: '0', isDense: true),
                  ),
                ),
                SizedBox(
                  width: 96,
                  child: Text(
                    money.format(cashCountTotal({d: quantities[d] ?? 0})),
                    textAlign: TextAlign.right,
                    style: TextStyle(color: (quantities[d] ?? 0) > 0 ? pos.ink : pos.muted, fontFeatures: tabular),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Open or close a till by counting each bill and coin, one row each, like the web POS.
/// Pops `{counts: [{value, quantity}], amount, description}`.
class CashCountSheet extends ConsumerStatefulWidget {
  const CashCountSheet({super.key, required this.title, required this.denominations, this.note, this.expected});

  final String title;
  final List<double> denominations;
  final String? note;

  /// For closing: the cash the store expects, to show over or short as the count goes.
  final double? expected;

  @override
  ConsumerState<CashCountSheet> createState() => _CashCountSheetState();
}

class _CashCountSheetState extends ConsumerState<CashCountSheet> {
  late final _fields = {for (final d in widget.denominations) d: TextEditingController()};
  final _description = TextEditingController();

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    _description.dispose();
    super.dispose();
  }

  Map<double, int> get _quantities => countQuantities(_fields);

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final money = ref.watch(currencyProvider);
    final quantities = _quantities;
    final total = cashCountTotal(quantities);
    final difference = widget.expected == null ? null : total - widget.expected!;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
            if (widget.note != null) ...[const SizedBox(height: 6), Text(widget.note!, style: TextStyle(color: pos.muted, height: 1.4))],
            const SizedBox(height: 12),
            // The rows scroll; the total and Save stay in view.
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CashCountFields(fields: _fields, onChanged: () => setState(() {})),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _description,
                      decoration: const InputDecoration(labelText: 'Note (optional)'),
                    ),
                    const SizedBox(height: 4),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Divider(height: 1, color: pos.hairline),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Total',
                    style: TextStyle(fontWeight: FontWeight.w700, color: pos.ink, fontSize: 16),
                  ),
                ),
                Text(
                  money.format(total),
                  style: TextStyle(fontWeight: FontWeight.w700, color: pos.ink, fontSize: 20, fontFeatures: tabular),
                ),
              ],
            ),
            if (difference != null) ...[
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Text('Expected ${money.format(widget.expected!)}', style: TextStyle(color: pos.muted)),
                  ),
                  Text(
                    overShortText(difference, money),
                    style: TextStyle(color: overShortColor(difference, pos), fontWeight: FontWeight.w600, fontFeatures: tabular),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 14),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(countRequest(quantities, _description.text)),
              child: Text('Save ${money.format(total)}'),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Even", "$2.00 over" or "$1.50 short".
String overShortText(double difference, Currency money) {
  if (difference.abs() < 0.005) return 'Even';
  return '${money.format(difference.abs())} ${difference > 0 ? 'over' : 'short'}';
}

Color overShortColor(double difference, Pos pos) {
  if (difference.abs() < 0.005) return pos.positive;
  return difference > 0 ? pos.ink : pos.danger;
}

/// One day of till counts: `GET registers/daily-counts?date=Y-m-d` (empty date = today).
final dailyCountsProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, date) async {
  final data = await ref.watch(apiProvider).get<Map>('registers/daily-counts', query: date.isEmpty ? null : {'date': date});
  return Map<String, dynamic>.from(data);
});

/// Every till session opened or closed on a day, with its opening and closing counts.
class DailyCountsScreen extends ConsumerStatefulWidget {
  const DailyCountsScreen({super.key});

  @override
  ConsumerState<DailyCountsScreen> createState() => _DailyCountsScreenState();
}

class _DailyCountsScreenState extends ConsumerState<DailyCountsScreen> {
  String _date = '';

  Future<void> _pick(String current) async {
    final initial = DateTime.tryParse(current) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked != null) setState(() => _date = _ymd(picked));
  }

  static String _ymd(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final data = ref.watch(dailyCountsProvider(_date));

    return Scaffold(
      appBar: AppBar(title: const Text('Daily cash counts')),
      body: data.when(
        loading: () => const LoadingView(),
        error: (e, _) => MessageView.error(e, onRetry: () => ref.invalidate(dailyCountsProvider(_date))),
        data: (day) {
          final date = day['date']?.toString() ?? _date;
          final sessions = [for (final s in (day['sessions'] as List? ?? const [])) Map<String, dynamic>.from(s as Map)];
          final parsed = DateTime.tryParse(date);
          final label = day['is_today'] == true ? 'Today' : (parsed == null ? date : MaterialLocalizations.of(context).formatMediumDate(parsed));
          return RefreshIndicator(
            onRefresh: () => ref.refresh(dailyCountsProvider(_date).future),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Previous day',
                      icon: const Icon(Icons.chevron_left),
                      onPressed: () => setState(() => _date = day['previous_day'].toString()),
                    ),
                    Expanded(
                      child: TextButton.icon(
                        onPressed: () => _pick(date),
                        icon: const Icon(Icons.calendar_today_outlined, size: 18),
                        label: Text(label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Next day',
                      icon: const Icon(Icons.chevron_right),
                      onPressed: day['is_today'] == true ? null : () => setState(() => _date = day['next_day'].toString()),
                    ),
                  ],
                ),
                if (sessions.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 48),
                    child: Column(
                      children: [
                        Icon(Icons.point_of_sale_outlined, size: 36, color: pos.muted),
                        const SizedBox(height: 10),
                        Text('No till was opened or closed this day.', style: TextStyle(color: pos.muted)),
                      ],
                    ),
                  ),
                for (final s in sessions) _SessionCard(session: s),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _SessionCard extends ConsumerWidget {
  const _SessionCard({required this.session});

  final Map<String, dynamic> session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pos = Pos.of(context);
    final money = ref.watch(currencyProvider);
    final closed = session['closed_at'] != null;
    final difference = session['difference'] == null ? null : toDouble(session['difference']);
    String who(String? at, Object? by) => [shortDate(at), if (by != null && by.toString().isNotEmpty) by.toString()].join(' · ');

    return PanelSection(
      title: session['register']?.toString() ?? 'Register',
      trailing: closed
          ? Text(
              overShortText(difference ?? 0, money),
              style: TextStyle(color: overShortColor(difference ?? 0, pos), fontWeight: FontWeight.w700, fontFeatures: tabular),
            )
          : Text(
              'Still open',
              style: TextStyle(color: pos.muted, fontWeight: FontWeight.w600),
            ),
      children: [
        _CountTile(
          title: 'Opening',
          subtitle: who(session['opened_at']?.toString(), session['opened_by']),
          total: toDouble(session['opening_total']),
          counts: session['opening_counts'],
        ),
        if (closed) ...[
          _CountTile(
            title: 'Closing',
            subtitle: who(session['closed_at']?.toString(), session['closed_by']),
            total: toDouble(session['closing_total']),
            counts: session['closing_counts'],
          ),
          ValueRow(label: 'Expected cash', value: money.format(toDouble(session['expected']))),
          ValueRow(label: 'Counted', value: money.format(toDouble(session['closing_total']))),
          ValueRow(label: 'Over / short', value: overShortText(difference ?? 0, money), valueColor: overShortColor(difference ?? 0, pos), strong: true),
          if (session['variance_approval'] case final Map approval)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Text(
                'Variance approved by ${approval['manager']}. ${approval['reason']}',
              ),
            ),
          if ((session['closing_note']?.toString() ?? '').isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Text(
                session['closing_note'].toString(),
                style: TextStyle(color: pos.muted, fontStyle: FontStyle.italic),
              ),
            ),
        ],
      ],
    );
  }
}

/// An opening or closing total that opens to show its bill and coin rows (when counted that way).
class _CountTile extends ConsumerWidget {
  const _CountTile({required this.title, required this.subtitle, required this.total, required this.counts});

  final String title;
  final String subtitle;
  final double total;
  final Object? counts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pos = Pos.of(context);
    final money = ref.watch(currencyProvider);
    final rows = [
      for (final r in (counts is List ? counts as List : const []))
        if (toInt((r as Map)['quantity']) != 0) Map<String, dynamic>.from(r),
    ];
    final header = Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(fontWeight: FontWeight.w600, color: pos.ink),
              ),
              Text(subtitle, style: TextStyle(color: pos.muted, fontSize: 13)),
            ],
          ),
        ),
        Text(
          money.format(total),
          style: TextStyle(fontWeight: FontWeight.w700, color: pos.ink, fontFeatures: tabular),
        ),
      ],
    );
    if (rows.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            if (counts == null) Text('Typed amount, not counted by bills and coins', style: TextStyle(color: pos.muted, fontSize: 12)),
          ],
        ),
      );
    }
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        title: header,
        tilePadding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        children: [
          for (final r in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  SizedBox(
                    width: 64,
                    child: Text(
                      denominationLabel(toDouble(r['value']), money),
                      style: TextStyle(color: pos.ink, fontWeight: FontWeight.w600),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      '× ${toInt(r['quantity'])}',
                      style: TextStyle(color: pos.muted, fontFeatures: tabular),
                    ),
                  ),
                  Text(
                    money.format(toDouble(r['amount'])),
                    style: TextStyle(color: pos.ink, fontFeatures: tabular),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
