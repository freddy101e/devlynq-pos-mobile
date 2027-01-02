import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import 'cash_count.dart';

typedef _SuggestionRequest = ({int registerId, int openingId, String counts});

final _suggestionProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>?, _SuggestionRequest>((ref, request) async {
      final api = ref.watch(apiProvider);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      if (!ref.mounted) return null;
      final response = await api.post<Map>(
        'registers/${request.registerId}/float-suggestion',
        {'opening_id': request.openingId, 'counts': jsonDecode(request.counts)},
      );
      final plan = response['suggestion'];
      return plan is Map ? Map<String, dynamic>.from(plan) : null;
    });

class CashFloatSuggestion extends ConsumerStatefulWidget {
  const CashFloatSuggestion({
    super.key,
    required this.registerId,
    required this.openingId,
    required this.opening,
    required this.quantities,
    required this.available,
  });

  final int registerId;
  final int? openingId;
  final double opening;
  final Map<double, int> quantities;
  final bool available;

  @override
  ConsumerState<CashFloatSuggestion> createState() =>
      _CashFloatSuggestionState();
}

class _CashFloatSuggestionState extends ConsumerState<CashFloatSuggestion> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final money = ref.watch(currencyProvider);
    final excess =
        (cashCountTotal(widget.quantities) * 100).round() -
        (widget.opening * 100).round();
    final removal = excess > 0 ? excess / 100 : 0.0;
    final openingId = widget.openingId;
    final request =
        _expanded && excess > 0 && widget.available && openingId != null
        ? (
            registerId: widget.registerId,
            openingId: openingId,
            counts: jsonEncode(countRequest(widget.quantities, '')['counts']),
          )
        : null;
    final suggestion = request == null
        ? null
        : ref.watch(_suggestionProvider(request));

    return PanelSection(
      children: [
        ExpansionTile(
          title: const Text(
            'Cash to take out',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            'Target: ${money.format(removal)}',
            style: TextStyle(color: pos.ink, fontFeatures: tabular),
          ),
          onExpansionChanged: (value) => setState(() => _expanded = value),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Text('Opening float: ${money.format(widget.opening)}'),
            const SizedBox(height: 8),
            if (excess < 0)
              Text(
                'The count is ${money.format(-excess / 100)} below the opening float.',
              )
            else if (excess == 0)
              const Text('The drawer already matches the opening float.')
            else if (!widget.available || request == null || suggestion == null)
              const Text('Update the store for bill and coin suggestions.')
            else
              suggestion.when(
                loading: () => const Text('Calculating a cash combination…'),
                error: (error, _) => Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(ApiException.from(error).message),
                    TextButton(
                      onPressed: () =>
                          ref.invalidate(_suggestionProvider(request)),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
                data: (plan) => plan == null
                    ? const Text(
                        'A cash combination is unavailable for this count.',
                      )
                    : _FloatPlan(plan: plan, money: money, removal: removal),
              ),
          ],
        ),
      ],
    );
  }
}

class _FloatPlan extends StatelessWidget {
  const _FloatPlan({
    required this.plan,
    required this.money,
    required this.removal,
  });

  final Map<String, dynamic> plan;
  final Currency money;
  final double removal;

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final remove = toDouble(plan['remove']);
    final remaining = toDouble(plan['remaining']);
    final rows = (plan['rows'] as List).cast<Map>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (remove < removal)
          Text(
            'The counted bills and coins cannot make the exact amount. This combination leaves ${money.format(remaining)} in the drawer.',
          ),
        Table(
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          border: TableBorder(
            horizontalInside: BorderSide(color: pos.hairline),
          ),
          children: [
            _row('Bill / coin', 'Take out', 'Leave in', strong: true),
            for (final row in rows)
              _row(
                denominationLabel(toDouble(row['value']), money),
                '${row['remove']}',
                '${row['keep']}',
              ),
            _row(
              'Cash total',
              money.format(remove),
              money.format(remaining),
              strong: true,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'In ones and twos: ${money.format(toDouble(plan['small_change']))} · 40% target: ${money.format(toDouble(plan['small_change_target']))}',
          style: TextStyle(color: pos.muted),
        ),
        const SizedBox(height: 6),
        Text(
          'Close using the full drawer count, then take out the suggested cash.',
          style: TextStyle(color: pos.muted),
        ),
      ],
    );
  }

  TableRow _row(
    String label,
    String remove,
    String keep, {
    bool strong = false,
  }) => TableRow(
    children: [
      for (final (index, value) in [label, remove, keep].indexed)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(
            value,
            textAlign: index == 0 ? TextAlign.start : TextAlign.end,
            style: TextStyle(
              fontWeight: strong ? FontWeight.w600 : null,
              fontFeatures: tabular,
            ),
          ),
        ),
    ],
  );
}
