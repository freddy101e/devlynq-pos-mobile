import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import 'order_detail_screen.dart';

/// Orders the user may see (all, or only their own, as their role allows).
class OrdersScreen extends ConsumerStatefulWidget {
  const OrdersScreen({super.key});

  @override
  ConsumerState<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends ConsumerState<OrdersScreen> {
  static const _statuses = {'all': 'All', 'open': 'Open', 'paid': 'Paid', 'void': 'Void', 'refunded': 'Refunded'};
  static const _periods = {'today': 'Today', 'week': 'This week', 'month': 'This month', 'all': 'Any time'};

  String _status = 'all';
  String _period = 'today';
  String _search = '';
  Timer? _debounce;
  final _scroll = ScrollController();

  final List<Map<String, dynamic>> _orders = [];
  int _page = 0;
  int _lastPage = 1;
  int _total = 0;
  bool _loading = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 400) _loadMore();
    });
    _reload();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    setState(() {
      _orders.clear();
      _page = 0;
      _lastPage = 1;
      _error = null;
    });
    await _loadMore();
  }

  Future<void> _loadMore() async {
    if (_loading || _page >= _lastPage) return;
    setState(() => _loading = true);
    try {
      final data = Map<String, dynamic>.from(await ref.read(apiProvider).get<Map>('orders', query: {
        'status': _status,
        'period': _period,
        if (_search.isNotEmpty) 'search': _search,
        'page': _page + 1,
        'per_page': 25,
      }));
      setState(() {
        _orders.addAll([for (final o in (data['data'] as List? ?? const [])) Map<String, dynamic>.from(o as Map)]);
        _page = toInt(data['current_page']) ?? _page + 1;
        _lastPage = toInt(data['last_page']) ?? _page;
        _total = toInt(data['total']) ?? _orders.length;
      });
    } catch (error) {
      setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final money = ref.watch(currencyProvider);
    ref.listen(salesVersionProvider, (_, _) => _reload());

    return Scaffold(
      appBar: AppBar(title: const Text('Orders')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: TextField(
              textInputAction: TextInputAction.search,
              onChanged: (value) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 350), () {
                  _search = value.trim();
                  _reload();
                });
              },
              decoration: const InputDecoration(hintText: 'Order code, customer or phone', prefixIcon: Icon(Icons.search)),
            ),
          ),
          SizedBox(
            height: 52,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
              scrollDirection: Axis.horizontal,
              children: [
                for (final e in _statuses.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(e.value),
                      selected: _status == e.key,
                      showCheckmark: false,
                      onSelected: (_) {
                        _status = e.key;
                        _reload();
                      },
                    ),
                  ),
                Container(width: 1, margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 8), color: pos.hairline),
                PopupMenuButton<String>(
                  initialValue: _period,
                  onSelected: (value) {
                    _period = value;
                    _reload();
                  },
                  itemBuilder: (_) => [for (final e in _periods.entries) PopupMenuItem(value: e.key, child: Text(e.value))],
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(border: Border.all(color: pos.hairline), borderRadius: BorderRadius.circular(99)),
                    child: Row(
                      children: [
                        Icon(Icons.calendar_today_outlined, size: 16, color: pos.muted),
                        const SizedBox(width: 6),
                        Text(_periods[_period]!, style: const TextStyle(fontWeight: FontWeight.w500)),
                        Icon(Icons.arrow_drop_down, color: pos.muted),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: pos.hairline),
          Expanded(
            child: _error != null && _orders.isEmpty
                ? MessageView.error(_error!, onRetry: _reload)
                : _orders.isEmpty && _loading
                    ? const LoadingView()
                    : _orders.isEmpty
                        ? MessageView(
                            icon: Icons.receipt_long_outlined,
                            title: 'No orders here',
                            body: _period == 'all' ? 'Try another filter.' : 'Try "Any time" to see older orders.',
                          )
                        : RefreshIndicator(
                            onRefresh: _reload,
                            child: ListView.separated(
                              controller: _scroll,
                              physics: const AlwaysScrollableScrollPhysics(),
                              itemCount: _orders.length + 1,
                              separatorBuilder: (_, _) => Divider(height: 1, color: pos.softHairline, indent: 16),
                              itemBuilder: (context, i) {
                                if (i == _orders.length) {
                                  return Padding(
                                    padding: const EdgeInsets.all(18),
                                    child: Center(
                                      child: _loading
                                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                                          : Text('$_total ${_total == 1 ? 'order' : 'orders'}', style: TextStyle(color: pos.muted)),
                                    ),
                                  );
                                }
                                final o = _orders[i];
                                return _OrderRow(order: o, money: money, onChanged: _reload);
                              },
                            ),
                          ),
          ),
        ],
      ),
    );
  }
}

class _OrderRow extends StatelessWidget {
  const _OrderRow({required this.order, required this.money, required this.onChanged});

  final Map<String, dynamic> order;
  final Currency money;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final who = (order['title']?.toString().isNotEmpty ?? false) ? order['title'].toString() : (order['customer']?.toString() ?? 'Walk-in');
    final due = toDouble(order['due']);
    return InkWell(
      onTap: () async {
        final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => OrderDetailScreen(orderId: toInt(order['id']) ?? 0)));
        if (changed == true) onChanged();
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(order['code']?.toString() ?? '', style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: tabular)),
                      const SizedBox(width: 8),
                      StatusPill(status: order['payment_status'].toString(), label: order['status_label'].toString()),
                      if ((toInt(order['edit_count']) ?? 0) > 0) ...[
                        const SizedBox(width: 6),
                        EditedMark(count: toInt(order['edit_count'])!),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$who · ${shortDate(order['created_at']?.toString())}${order['author'] == null ? '' : ' · ${order['author']}'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: pos.muted, fontSize: 13),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(money.format(toDouble(order['total'])), style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: tabular)),
                if (due > 0) Text('${money.format(due)} due', style: TextStyle(color: pos.danger, fontSize: 12, fontFeatures: tabular)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Shared by order details: ask why an order is voided.
Future<String?> askVoidReason(BuildContext context) {
  final reason = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Void this order?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Stock goes back and the order stays in the list as void. This can\'t be undone.'),
          const SizedBox(height: 14),
          TextField(controller: reason, autofocus: true, decoration: const InputDecoration(labelText: 'Reason')),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        TextButton(
          onPressed: () {
            if (reason.text.trim().isEmpty) {
              showMessage(context, 'Give a reason for voiding.');
              return;
            }
            Navigator.of(context).pop(reason.text.trim());
          },
          child: Text('Void order', style: TextStyle(color: Pos.of(context).danger)),
        ),
      ],
    ),
  );
}

String errorText(Object error) => ApiException.from(error).message;

/// Marks an order that was changed after it was first saved, like the web orders list.
class EditedMark extends StatelessWidget {
  const EditedMark({super.key, required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final label = count == 1 ? 'Edited once' : 'Edited $count times';
    return Tooltip(
      message: label,
      child: Semantics(
        label: label,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.history, size: 15, color: pos.muted),
            const SizedBox(width: 2),
            ExcludeSemantics(child: Text('$count', style: TextStyle(color: pos.muted, fontSize: 12, fontWeight: FontWeight.w600, fontFeatures: tabular))),
          ],
        ),
      ),
    );
  }
}
