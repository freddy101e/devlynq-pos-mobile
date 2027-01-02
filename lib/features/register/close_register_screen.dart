import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import 'cash_count.dart';
import 'cash_float_suggestion.dart';

/// How the till's expected cash adds up, with every entry: `GET registers/{id}/closing-summary`.
final closingSummaryProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, int>((ref, id) async {
  return Map<String, dynamic>.from(await ref.watch(apiProvider).get<Map>('registers/$id/closing-summary'));
});

List<Map<String, dynamic>> _list(Object? value) => [
  for (final e in (value is List ? value : const [])) Map<String, dynamic>.from(e as Map),
];

/// Closing a till, full screen: what should be in the drawer and why (opening, cash sales, change,
/// cash refunds, cash in and out), the sales that are not cash, then the bill and coin count.
/// Returns the saved closing after the server accepts the count.
class CloseRegisterScreen extends ConsumerStatefulWidget {
  const CloseRegisterScreen({super.key, required this.registerId, required this.name, required this.balance});

  final int registerId;
  final String name;

  /// The till's balance from the session: the expected cash if the summary can't be loaded.
  final double balance;

  @override
  ConsumerState<CloseRegisterScreen> createState() => _CloseRegisterScreenState();
}

class _CloseRegisterScreenState extends ConsumerState<CloseRegisterScreen> {
  late final Map<double, TextEditingController> _fields = {
    for (final d in ref.read(appProvider).session!.cashDenominations) d: TextEditingController(),
  };
  final _description = TextEditingController();
  bool _closing = false;

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    _description.dispose();
    super.dispose();
  }

  Future<void> _close(double expected, int? openingId) async {
    final quantities = countQuantities(_fields);
    final counted = cashCountTotal(quantities);
    final money = ref.read(currencyProvider);
    final needsApproval = (counted * 100).round() != (expected * 100).round();
    final approval = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => _CloseConfirmation(
        title: 'Close ${widget.name}?',
        expected: expected,
        counted: counted,
        money: money,
        needsApproval: needsApproval,
        supportsApproval: openingId != null,
      ),
    );
    if (approval == null || !mounted) return;

    setState(() => _closing = true);
    try {
      final result = await ref
          .read(apiProvider)
          .post<Map>('registers/close/${widget.registerId}', {
            ...countRequest(quantities, _description.text),
            'opening_id': ?openingId,
            if (openingId != null) 'expected_cash': expected,
            ...approval,
          });
      if (mounted) Navigator.of(context).pop(Map<String, dynamic>.from(result));
    } catch (error) {
      if (!mounted) return;
      showMessage(context, ApiException.from(error).message);
      ref.invalidate(closingSummaryProvider(widget.registerId));
    } finally {
      if (mounted) setState(() => _closing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final money = ref.watch(currencyProvider);
    final summary = ref.watch(closingSummaryProvider(widget.registerId));
    final data = summary.value;
    final cash = data?['cash'] is Map ? Map<String, dynamic>.from(data!['cash'] as Map) : null;
    final expected = cash == null ? widget.balance : toDouble(cash['expected']);
    final quantities = countQuantities(_fields);
    final counted = cashCountTotal(quantities);
    final difference = counted - expected;

    return Scaffold(
      appBar: AppBar(title: Text('Close ${widget.name}')),
      body: Column(
        children: [
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => ref.refresh(closingSummaryProvider(widget.registerId).future),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                children: [
                  _ExpectedCard(expected: expected, summary: data),
                  if (summary.isLoading && data == null)
                    const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
                  else if (summary.hasError && data == null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Row(
                        children: [
                          Icon(Icons.info_outline, color: pos.muted, size: 20),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Reload the drawer breakdown before closing the register.',
                              style: TextStyle(color: pos.muted),
                            ),
                          ),
                          TextButton(onPressed: () => ref.invalidate(closingSummaryProvider(widget.registerId)), child: const Text('Retry')),
                        ],
                      ),
                    )
                  else if (data != null && cash != null) ...[
                    _DrawerSection(summary: data, cash: cash),
                    _NotInDrawerSection(summary: data),
                  ],
                  PanelSection(
                    title: 'Count the drawer',
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          CashCountFields(fields: _fields, onChanged: () => setState(() {})),
                          const SizedBox(height: 14),
                          TextField(controller: _description, decoration: const InputDecoration(labelText: 'Note (optional)')),
                        ],
                      ),
                    ],
                  ),
                  if (cash?['opening'] != null) ...[
                    const SizedBox(height: 12),
                    CashFloatSuggestion(
                      registerId: widget.registerId,
                      openingId: toInt(data?['opening_id']),
                      opening: toDouble(cash!['opening']),
                      quantities: quantities,
                      available: data?['float_suggestion_available'] == true,
                    ),
                  ],
                ],
              ),
            ),
          ),
          // The count against the expected cash stays in view while counting.
          Material(
            color: pos.panel,
            elevation: 8,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Counted ${money.format(counted)}',
                            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17, color: pos.ink, fontFeatures: tabular),
                          ),
                          if (counted == 0)
                            Text('Count the drawer below', style: TextStyle(color: pos.muted))
                          else
                            Text(
                              overShortText(difference, money),
                              key: const ValueKey('over-short'),
                              style: TextStyle(color: overShortColor(difference, pos), fontWeight: FontWeight.w600, fontFeatures: tabular),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    FilledButton.icon(
                      key: const ValueKey('close-register'),
                      onPressed: _closing || summary.isLoading || cash == null
                          ? null
                          : () => _close(expected, toInt(data?['opening_id'])),
                      icon: const Icon(Icons.lock_outline),
                      label: const Text('Close register'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CloseConfirmation extends StatefulWidget {
  const _CloseConfirmation({
    required this.title,
    required this.expected,
    required this.counted,
    required this.money,
    required this.needsApproval,
    required this.supportsApproval,
  });

  final String title;
  final double expected;
  final double counted;
  final Currency money;
  final bool needsApproval;
  final bool supportsApproval;

  @override
  State<_CloseConfirmation> createState() => _CloseConfirmationState();
}

class _CloseConfirmationState extends State<_CloseConfirmation> {
  String _reason = '';
  String _username = '';
  String _password = '';

  @override
  Widget build(BuildContext context) {
    final canClose =
        !widget.needsApproval ||
        (widget.supportsApproval &&
            _reason.trim().isNotEmpty &&
            _username.trim().isNotEmpty &&
            _password.isNotEmpty);
    return AlertDialog(
      title: Text(widget.title),
      scrollable: true,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.counted == 0 && widget.expected > 0)
            const Text('Nothing was counted.'),
          ValueRow(
            label: 'Expected cash',
            value: widget.money.format(widget.expected),
          ),
          ValueRow(
            label: 'Counted cash',
            value: widget.money.format(widget.counted),
          ),
          ValueRow(
            label: 'Over / short',
            value: overShortText(
              widget.counted - widget.expected,
              widget.money,
            ),
          ),
          if (widget.needsApproval)
            if (widget.supportsApproval) ...[
              const SizedBox(height: 12),
              const Text('Manager approval required'),
              TextField(
                decoration: const InputDecoration(
                  labelText: 'Explain the cash difference',
                ),
                maxLength: 1000,
                onChanged: (value) => setState(() => _reason = value),
              ),
              TextField(
                decoration: const InputDecoration(
                  labelText: 'Manager username',
                ),
                maxLength: 255,
                autocorrect: false,
                onChanged: (value) => setState(() => _username = value),
              ),
              TextField(
                decoration: const InputDecoration(
                  labelText: 'Manager password',
                ),
                maxLength: 255,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                onChanged: (value) => setState(() => _password = value),
              ),
            ] else
              const Text('Update the store to approve a cash difference.'),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Keep counting'),
        ),
        FilledButton(
          onPressed: canClose
              ? () => Navigator.pop(context, <String, dynamic>{
                  if (widget.needsApproval) ...{
                    'variance_reason': _reason.trim(),
                    'manager_username': _username.trim(),
                    'password': _password,
                  },
                })
              : null,
          child: Text(
            widget.needsApproval ? 'Approve and close' : 'Close register',
          ),
        ),
      ],
    );
  }
}

/// The headline: the cash that should be in the drawer now.
class _ExpectedCard extends ConsumerWidget {
  const _ExpectedCard({required this.expected, required this.summary});

  final double expected;
  final Map<String, dynamic>? summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pos = Pos.of(context);
    final money = ref.watch(currencyProvider);
    final orders = toInt(summary?['orders']) ?? 0;
    final opened = [
      if (summary?['opened_at'] != null) 'Opened ${shortDate(summary!['opened_at'].toString())}',
      if ((summary?['opened_by']?.toString() ?? '').isNotEmpty) summary!['opened_by'].toString(),
      if (summary != null) orders == 1 ? '1 order' : '$orders orders',
    ].join(' · ');
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      decoration: BoxDecoration(color: pos.accentTint, borderRadius: BorderRadius.circular(pos.radius)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Cash that should be in the drawer', style: TextStyle(color: pos.ink, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(
            money.format(expected),
            style: TextStyle(fontSize: 36, height: 1.1, fontWeight: FontWeight.w700, letterSpacing: -0.6, color: pos.ink, fontFeatures: tabular),
          ),
          if (opened.isNotEmpty) ...[const SizedBox(height: 4), Text(opened, style: TextStyle(color: pos.muted, fontSize: 13))],
          const SizedBox(height: 6),
          Text('Card and transfer payments are not cash, so they are not expected in the drawer.', style: TextStyle(color: pos.muted, fontSize: 13, height: 1.35)),
        ],
      ),
    );
  }
}

/// Opening + cash sales after change − refunds + cash in − cash out = expected.
class _DrawerSection extends ConsumerWidget {
  const _DrawerSection({required this.summary, required this.cash});

  final Map<String, dynamic> summary;
  final Map<String, dynamic> cash;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final money = ref.watch(currencyProvider);
    final pos = Pos.of(context);
    final sales = _list(summary['cash_sales']);
    final opening = _list(summary['opening_counts']).where((r) => (toInt(r['quantity']) ?? 0) > 0).toList();
    final other = toDouble(cash['other']);
    final cashSales = cash['sales_after_change'] == null
        ? toDouble(cash['sales']) - toDouble(cash['change'])
        : toDouble(cash['sales_after_change']);

    return PanelSection(
      title: 'How the drawer adds up',
      children: [
        _SumRow(
          label: 'Opening cash',
          subtitle: opening.isEmpty ? null : 'Counted by bills and coins',
          amount: toDouble(cash['opening']),
          sign: '',
          children: [
            for (final r in opening)
              _EntryRow(
                title: '${denominationLabel(toDouble(r['value']), money)} × ${toInt(r['quantity'])}',
                amount: money.format(toDouble(r['amount'])),
              ),
          ],
        ),
        _SumRow(
          label: 'Cash sales after change',
          amount: cashSales.abs(),
          sign: cashSales < 0 ? '−' : '+',
          empty: 'No cash sales yet',
          children: [
            for (final e in sales.where(
              (e) => e['type'] == 'payment' || e['type'] == 'change',
            ))
              _entry(e, money),
          ],
        ),
        if (toDouble(cash['refunds']) > 0)
          _SumRow(
            label: 'Cash refunds',
            amount: toDouble(cash['refunds']),
            sign: '−',
            children: [for (final e in sales.where((e) => e['type'] == 'refund')) _entry(e, money)],
          ),
        _SumRow(
          label: 'Cash in',
          amount: toDouble(cash['cash_in']),
          sign: '+',
          empty: 'No cash added',
          children: [for (final e in _list(summary['cash_ins'])) _entry(e, money)],
        ),
        _SumRow(
          label: 'Cash out',
          amount: toDouble(cash['cash_out']),
          sign: '−',
          empty: 'No cash taken out',
          children: [for (final e in _list(summary['cash_outs'])) _entry(e, money)],
        ),
        if (other.abs() >= 0.005) _SumRow(label: 'Other cash', amount: other.abs(), sign: other > 0 ? '+' : '−'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Row(
            children: [
              Expanded(child: Text('Expected in the drawer', style: TextStyle(fontWeight: FontWeight.w700, color: pos.ink, fontSize: 16))),
              Text(money.format(toDouble(cash['expected'])), style: TextStyle(fontWeight: FontWeight.w700, color: pos.ink, fontSize: 17, fontFeatures: tabular)),
            ],
          ),
        ),
      ],
    );
  }
}

/// Card, transfer and other non-cash payments, each with its entries.
class _NotInDrawerSection extends ConsumerWidget {
  const _NotInDrawerSection({required this.summary});

  final Map<String, dynamic> summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final money = ref.watch(currencyProvider);
    final pos = Pos.of(context);
    final types = _list(summary['payments']).where((p) => p['is_cash'] != true).toList();
    return PanelSection(
      title: 'Not in the drawer',
      trailing: Text(money.format(toDouble(summary['not_in_drawer'])), style: TextStyle(color: pos.muted, fontWeight: FontWeight.w700, fontFeatures: tabular)),
      children: [
        if (types.isEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text('No card or transfer payments in this session.', style: TextStyle(color: pos.muted)),
          ),
        for (final t in types)
          _SumRow(
            label: t['label']?.toString() ?? 'Payment',
            subtitle: toInt(t['count']) == 1 ? '1 payment' : '${toInt(t['count']) ?? 0} payments',
            amount: toDouble(t['net']),
            sign: '',
            children: [for (final e in _list(t['entries'])) _entry(e, money)],
          ),
        ValueRow(label: 'All sales, cash and other', value: money.format(toDouble(summary['sales_total'])), strong: true),
      ],
    );
  }
}

Widget _entry(Map<String, dynamic> e, Currency money) {
  final order = e['order']?.toString();
  final note = e['description']?.toString() ?? '';
  final title = switch (e['type']) {
    'change' => 'Change given${order != null ? ' · $order' : ''}',
    'refund' => 'Refund${order != null ? ' · $order' : ''}',
    'cash_in' || 'cash_out' => note.isNotEmpty ? note : (e['type'] == 'cash_in' ? 'Cash in' : 'Cash out'),
    _ => order ?? 'Payment',
  };
  final by = e['by']?.toString() ?? '';
  return _EntryRow(
    title: title,
    subtitle: [shortDate(e['at']?.toString()), if (by.isNotEmpty) by].where((s) => s.isNotEmpty).join(' · '),
    amount: '${e['type'] == 'change' ? '− ' : ''}${money.format(toDouble(e['value']))}',
  );
}

/// A total that opens to show the entries behind it. Closed by default.
class _SumRow extends ConsumerStatefulWidget {
  const _SumRow({required this.label, required this.amount, required this.sign, this.subtitle, this.empty, this.children = const []});

  final String label;
  final String? subtitle;
  final double amount;

  /// '+', '−' or '' (no sign).
  final String sign;

  /// Shown under the label when there is nothing to open.
  final String? empty;
  final List<Widget> children;

  @override
  ConsumerState<_SumRow> createState() => _SumRowState();
}

class _SumRowState extends ConsumerState<_SumRow> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final money = ref.watch(currencyProvider);
    final canOpen = widget.children.isNotEmpty;
    final count = widget.children.length;
    final subtitle = widget.subtitle ?? (canOpen ? (count == 1 ? '1 entry' : '$count entries') : widget.empty);
    final signColor = switch (widget.sign) {
      '+' => pos.positive,
      '−' => pos.danger,
      _ => pos.ink,
    };
    final zero = widget.amount.abs() < 0.005;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: canOpen ? () => setState(() => _open = !_open) : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.label, style: TextStyle(fontWeight: FontWeight.w600, color: pos.ink)),
                      if (subtitle != null) Text(subtitle, style: TextStyle(color: pos.muted, fontSize: 13)),
                    ],
                  ),
                ),
                Text(
                  '${widget.sign.isEmpty || zero ? '' : '${widget.sign} '}${money.format(widget.amount)}',
                  style: TextStyle(fontWeight: FontWeight.w700, color: zero ? pos.muted : signColor, fontFeatures: tabular),
                ),
                SizedBox(
                  width: 32,
                  child: canOpen
                      ? AnimatedRotation(
                          turns: _open ? 0.5 : 0,
                          duration: const Duration(milliseconds: 180),
                          child: Icon(Icons.expand_more, color: pos.muted),
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          alignment: Alignment.topCenter,
          child: _open
              ? Container(
                  color: pos.ground,
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: widget.children),
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({required this.title, required this.amount, this.subtitle});

  final String title;
  final String? subtitle;
  final String amount;

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(color: pos.ink, fontWeight: FontWeight.w500)),
                if ((subtitle ?? '').isNotEmpty) Text(subtitle!, style: TextStyle(color: pos.muted, fontSize: 12)),
              ],
            ),
          ),
          Text(amount, style: TextStyle(color: pos.ink, fontFeatures: tabular)),
        ],
      ),
    );
  }
}
