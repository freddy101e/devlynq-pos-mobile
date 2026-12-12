import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';

/// The order's edits, newest first (`GET orders/{id}/history`).
final orderHistoryProvider = FutureProvider.autoDispose.family<List<Map<String, dynamic>>, int>((ref, id) async {
  final list = await ref.watch(apiProvider).get<List>('orders/$id/history');
  return [for (final e in list) Map<String, dynamic>.from(e as Map)];
});

/// "Edit history" on the order screen. Shows nothing until the order has been edited.
class OrderHistorySection extends ConsumerWidget {
  const OrderHistorySection({super.key, required this.orderId});

  final int orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final edits = ref.watch(orderHistoryProvider(orderId)).value ?? const [];
    if (edits.isEmpty) return const SizedBox.shrink();
    final last = edits.first;
    final pos = Pos.of(context);
    final who = last['author']?.toString();
    return PanelSection(
      title: 'Edit history',
      children: [
        InkWell(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => OrderHistoryScreen(orderId: orderId, edits: edits))),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Icon(Icons.history, size: 22, color: pos.muted),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(edits.length == 1 ? 'Edited once' : 'Edited ${edits.length} times', style: TextStyle(color: pos.ink, fontWeight: FontWeight.w600)),
                      Text(
                        'Last edit ${editDate(last['created_at'])}${who != null && who.isNotEmpty ? ' · $who' : ''}',
                        style: TextStyle(color: pos.muted, fontSize: 13),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, size: 20, color: pos.muted),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Every edit of one order, worded like the web's History tab.
class OrderHistoryScreen extends ConsumerWidget {
  const OrderHistoryScreen({super.key, required this.orderId, required this.edits});

  final int orderId;
  final List<Map<String, dynamic>> edits;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('Edit history')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [for (final edit in edits) _EditCard(edit: edit)],
      ),
    );
  }
}

class _EditCard extends ConsumerWidget {
  const _EditCard({required this.edit});

  final Map<String, dynamic> edit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pos = Pos.of(context);
    final money = ref.watch(currencyProvider);
    final changes = [for (final c in (edit['changes'] as List? ?? const [])) Map<String, dynamic>.from(c as Map)];
    final author = edit['author']?.toString();
    final meta = [editDate(edit['created_at']), if (author != null && author.isNotEmpty) author, sourceLabel(edit['source']?.toString())].where((s) => s.isNotEmpty).join(' · ');

    return PanelSection(
      title: 'Edit #${edit['number']}',
      trailing: Text(meta, style: TextStyle(color: pos.muted, fontSize: 13)),
      children: [
        for (final c in changes)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(_icon(c['type']?.toString()), size: 20, color: _tone(pos, c['type']?.toString())),
                const SizedBox(width: 12),
                Expanded(child: Text(describeChange(c, money), style: TextStyle(color: pos.ink, fontFeatures: tabular))),
              ],
            ),
          ),
        if (changes.isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text('Nothing visible changed.', style: TextStyle(color: pos.muted))),
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            title: Text('Items before and after', style: TextStyle(color: pos.muted, fontWeight: FontWeight.w600, fontSize: 14)),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            children: [
              _Snapshot(title: 'Before', snapshot: edit['before'], money: money),
              const SizedBox(height: 12),
              _Snapshot(title: 'After', snapshot: edit['after'], money: money),
            ],
          ),
        ),
      ],
    );
  }

  static IconData _icon(String? type) => switch (type) {
        'added' => Icons.add_circle_outline,
        'removed' => Icons.remove_circle_outline,
        'quantity' => Icons.swap_horiz,
        'price' => Icons.sell_outlined,
        _ => Icons.edit_outlined,
      };

  static Color _tone(Pos pos, String? type) => switch (type) {
        'added' => pos.positive,
        'removed' => pos.danger,
        _ => pos.muted,
      };
}

class _Snapshot extends StatelessWidget {
  const _Snapshot({required this.title, required this.snapshot, required this.money});

  final String title;
  final Object? snapshot;
  final Currency money;

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final data = snapshot is Map ? Map<String, dynamic>.from(snapshot as Map) : const <String, dynamic>{};
    final lines = [for (final l in (data['lines'] as List? ?? const [])) Map<String, dynamic>.from(l as Map)];
    final style = TextStyle(color: pos.ink, fontFeatures: tabular, fontSize: 14);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title.toUpperCase(), style: TextStyle(color: pos.muted, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.6)),
        const SizedBox(height: 4),
        for (final l in lines)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                Expanded(child: Text('${formatQuantity(l['quantity'])}× ${itemName(l)}', style: style)),
                Text(money.format(toDouble(l['total_price'])), style: style),
              ],
            ),
          ),
        if (lines.isEmpty) Text('No items', style: TextStyle(color: pos.muted)),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(child: Text('Total', style: style.copyWith(fontWeight: FontWeight.w700))),
            Text(money.format(toDouble(data['total'])), style: style.copyWith(fontWeight: FontWeight.w700)),
          ],
        ),
      ],
    );
  }
}

/// The server sends the store's local time ("2026-12-11 19:17:18"); show it like the rest of the app.
String editDate(Object? value) => value == null ? '' : shortDate(value.toString());

String sourceLabel(String? source) => switch (source) {
      'web' => 'Web',
      'app' => 'App',
      'system' => 'System',
      null => '',
      _ => source,
    };

/// Quantities up to 3 decimals, without trailing zeros (2, 1.5, 0.125).
String formatQuantity(Object? value) {
  final text = toDouble(value).toStringAsFixed(3);
  return text.contains('.') ? text.replaceFirst(RegExp(r'\.?0+$'), '') : text;
}

String itemName(Map<String, dynamic> change) {
  final name = change['name']?.toString() ?? '';
  final unit = change['unit']?.toString() ?? '';
  return unit.isEmpty ? name : '$name ($unit)';
}

const _fieldNames = {
  'customer': 'Customer',
  'type': 'Type',
  'title': 'Name or table',
  'discount': 'Discount',
  'total_coupons': 'Coupons',
  'shipping': 'Shipping',
  'tax_value': 'Taxes',
  'total': 'Total',
};

const _moneyFields = {'discount', 'total_coupons', 'shipping', 'tax_value', 'total'};

const _typeNames = {'takeaway': 'Take Away', 'delivery': 'Delivery', 'dine-in': 'Dine in'};

String _fieldValue(String field, Object? value, Currency money) {
  if (value == null || value.toString().isEmpty) return 'none';
  if (_moneyFields.contains(field)) return money.format(toDouble(value));
  if (field == 'type') return _typeNames[value.toString()] ?? value.toString();
  return value.toString();
}

/// One change in words, the same as the web POS's History tab.
String describeChange(Map<String, dynamic> c, Currency money) {
  final item = itemName(c);
  switch (c['type']) {
    case 'added':
      return 'Added ${formatQuantity(c['after_quantity'])}× $item (${money.format(toDouble(c['after_total']))})';
    case 'removed':
      return 'Removed ${formatQuantity(c['before_quantity'])}× $item (${money.format(toDouble(c['before_total']))})';
    case 'quantity':
      return '$item: quantity ${formatQuantity(c['before_quantity'])} → ${formatQuantity(c['after_quantity'])}';
    case 'price':
      return '$item: price ${money.format(toDouble(c['before_total']))} → ${money.format(toDouble(c['after_total']))}';
    case 'field':
      final field = c['field']?.toString() ?? '';
      return '${_fieldNames[field] ?? field}: ${_fieldValue(field, c['before'], money)} → ${_fieldValue(field, c['after'], money)}';
  }
  return '';
}
