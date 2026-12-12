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
  static const _statuses = {
    'all': 'All',
    'open': 'Open',
    'paid': 'Paid',
    'void': 'Void',
    'refunded': 'Refunded',
  };
  static const _periods = {
    'today': 'Today',
    'week': 'This week',
    'month': 'This month',
    'all': 'Any time',
  };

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
  int _generation = 0;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 400) {
        _loadMore();
      }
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
    if (!mounted) return;
    setState(() {
      _generation++;
      _loading = false;
      _orders.clear();
      _page = 0;
      _lastPage = 1;
      _error = null;
    });
    await _loadMore();
  }

  Future<void> _loadMore() async {
    if (_loading || _page >= _lastPage) return;
    final generation = _generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = Map<String, dynamic>.from(
        await ref
            .read(apiProvider)
            .get<Map>(
              'orders',
              query: {
                'status': _status,
                'period': _period,
                if (_search.isNotEmpty) 'search': _search,
                'page': _page + 1,
                'per_page': 25,
              },
            ),
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _orders.addAll([
          for (final o in (data['data'] as List? ?? const []))
            Map<String, dynamic>.from(o as Map),
        ]);
        _page = toInt(data['current_page']) ?? _page + 1;
        _lastPage = toInt(data['last_page']) ?? _page;
        _total = toInt(data['total']) ?? _orders.length;
      });
    } catch (error) {
      if (mounted && generation == _generation) setState(() => _error = error);
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final money = ref.watch(currencyProvider);
    ref.listen(salesVersionProvider, (_, _) => _reload());

    return Scaffold(
      appBar: AppBar(
        title: const Text('Orders'),
        actions: [
          IconButton(
            tooltip: 'Refresh orders',
            onPressed: _reload,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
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
              decoration: const InputDecoration(
                hintText: 'Search code, customer or phone',
                prefixIcon: Icon(Icons.search),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '$_total ${_total == 1 ? 'order' : 'orders'}',
                        style: TextStyle(
                          color: pos.muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'Filter by date',
                      initialValue: _period,
                      onSelected: (value) {
                        _period = value;
                        _reload();
                      },
                      itemBuilder: (_) => [
                        for (final entry in _periods.entries)
                          PopupMenuItem(
                            value: entry.key,
                            child: Text(entry.value),
                          ),
                      ],
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.calendar_today_outlined,
                              size: 16,
                              color: pos.accent,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _periods[_period]!,
                              style: TextStyle(
                                color: pos.ink,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const Icon(Icons.expand_more, size: 18),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final entry in _statuses.entries)
                      ChoiceChip(
                        label: Text(entry.value),
                        selected: _status == entry.key,
                        showCheckmark: false,
                        onSelected: (_) {
                          _status = entry.key;
                          _reload();
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: _error != null && _orders.isEmpty
                ? MessageView.error(_error!, onRetry: _reload)
                : _orders.isEmpty && _loading
                ? const LoadingView()
                : _orders.isEmpty
                ? MessageView(
                    icon: Icons.receipt_long_outlined,
                    title: 'No orders here',
                    body: _period == 'all'
                        ? 'Try another filter.'
                        : 'Try "Any time" to see older orders.',
                  )
                : RefreshIndicator(
                    onRefresh: _reload,
                    child: ListView.separated(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                      physics: const AlwaysScrollableScrollPhysics(),
                      itemCount: _orders.length + 1,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, i) {
                        if (i == _orders.length) {
                          return Padding(
                            padding: const EdgeInsets.all(18),
                            child: Center(
                              child: _loading
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : Text(
                                      '$_total ${_total == 1 ? 'order' : 'orders'}',
                                      style: TextStyle(color: pos.muted),
                                    ),
                            ),
                          );
                        }
                        final o = _orders[i];
                        return OrderListCard(
                          order: o,
                          money: money,
                          onChanged: _reload,
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class OrderListCard extends StatelessWidget {
  const OrderListCard({
    super.key,
    required this.order,
    required this.money,
    required this.onChanged,
  });
  final Map<String, dynamic> order;
  final Currency money;
  final VoidCallback onChanged;
  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final due = toDouble(order['due']);
    final title = (order['title']?.toString().isNotEmpty ?? false)
        ? order['title'].toString()
        : (order['customer']?.toString() ?? 'Walk-in');
    return Material(
      color: pos.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(pos.radius),
        side: BorderSide(color: pos.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () async {
          final changed = await Navigator.of(context).push<bool>(
            MaterialPageRoute(
              builder: (_) =>
                  OrderDetailScreen(orderId: toInt(order['id']) ?? 0),
            ),
          );
          if (changed == true) onChanged();
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          order['code']?.toString() ?? '',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontFeatures: tabular,
                            color: pos.ink,
                          ),
                        ),
                        if ((toInt(order['edit_count']) ?? 0) > 0)
                          EditedMark(count: toInt(order['edit_count'])!),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    money.format(toDouble(order['total'])),
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      fontFeatures: tabular,
                      color: pos.ink,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: pos.ink, fontWeight: FontWeight.w500),
              ),
              const SizedBox(height: 6),
              Text(
                '${shortDate(order['created_at']?.toString())}${order['author'] == null ? '' : ' · ${order['author']}'}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: pos.muted, fontSize: 12),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  StatusPill(
                    status: order['payment_status'].toString(),
                    label: order['status_label'].toString(),
                  ),
                  if (due > 0)
                    Text(
                      '${money.format(due)} remaining',
                      style: TextStyle(
                        color: pos.muted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        fontFeatures: tabular,
                      ),
                    ),
                ],
              ),
            ],
          ),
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
          const Text(
            'Stock goes back and the order stays in the list as void. This can\'t be undone.',
          ),
          const SizedBox(height: 14),
          TextField(
            controller: reason,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Reason'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () {
            if (reason.text.trim().isEmpty) {
              showMessage(context, 'Give a reason for voiding.');
              return;
            }
            Navigator.of(context).pop(reason.text.trim());
          },
          child: Text(
            'Void order',
            style: TextStyle(color: Pos.of(context).danger),
          ),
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
            ExcludeSemantics(
              child: Text(
                '$count',
                style: TextStyle(
                  color: pos.muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  fontFeatures: tabular,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
