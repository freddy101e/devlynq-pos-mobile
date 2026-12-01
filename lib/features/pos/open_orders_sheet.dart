import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import 'pos_models.dart';

final openOrdersProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  ref.watch(salesVersionProvider);
  final data = Map<String, dynamic>.from(await ref.watch(apiProvider).get<Map>('orders', query: {'status': 'open', 'per_page': 50}));
  return [for (final o in (data['data'] as List? ?? const [])) Map<String, dynamic>.from(o as Map)];
});

/// Loads an order (held, unpaid or partly paid) into the till.
Future<bool> openOrderInPos(BuildContext context, WidgetRef ref, int orderId) async {
  final cart = ref.read(cartProvider);
  if (!cart.isEmpty && cart.orderId != orderId) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Replace the current order?'),
        content: const Text('The items in the till now are removed. Hold them first if you need them.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Keep it')),
          FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(96, 44)), onPressed: () => Navigator.of(context).pop(true), child: const Text('Replace')),
        ],
      ),
    );
    if (ok != true) return false;
  }
  try {
    final order = Map<String, dynamic>.from(await ref.read(apiProvider).get<Map>('orders/$orderId'));
    if (order['can_edit'] != true) throw ApiException('Order ${order['code']} is ${order['status_label']} and can\'t be changed.');
    ref.read(cartProvider.notifier).loadOrder(order);
    return true;
  } catch (error) {
    if (context.mounted) showMessage(context, ApiException.from(error).message);
    return false;
  }
}

Future<void> showOpenOrdersSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const FractionallySizedBox(heightFactor: 0.85, child: _OpenOrders()),
  );
}

class _OpenOrders extends ConsumerWidget {
  const _OpenOrders();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pos = Pos.of(context);
    final money = ref.watch(currencyProvider);
    final orders = ref.watch(openOrdersProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
          child: Row(
            children: [
              Expanded(child: Text('Open orders', style: Theme.of(context).textTheme.titleLarge)),
              IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: () => ref.invalidate(openOrdersProvider)),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Text('Held, unpaid and partly paid orders. Tap one to change it or take payment.', style: TextStyle(color: pos.muted)),
        ),
        Divider(height: 1, color: pos.hairline),
        Expanded(
          child: orders.when(
            loading: () => const LoadingView(),
            error: (e, _) => MessageView.error(e, onRetry: () => ref.invalidate(openOrdersProvider)),
            data: (list) => list.isEmpty
                ? const MessageView(icon: Icons.inbox_outlined, title: 'No open orders', body: 'Orders you hold or leave unpaid show here.')
                : ListView.separated(
                    itemCount: list.length,
                    separatorBuilder: (_, _) => Divider(height: 1, color: pos.softHairline, indent: 20),
                    itemBuilder: (context, i) {
                      final o = list[i];
                      final title = (o['title']?.toString().isNotEmpty ?? false) ? o['title'].toString() : (o['customer']?.toString() ?? 'Walk-in');
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Row(
                            children: [
                              StatusPill(status: o['payment_status'].toString(), label: o['status_label'].toString()),
                              const SizedBox(width: 8),
                              Flexible(child: Text('${o['code']} · ${shortDate(o['created_at']?.toString())}', overflow: TextOverflow.ellipsis, style: TextStyle(color: pos.muted, fontSize: 13))),
                            ],
                          ),
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(money.format(toDouble(o['due'])), style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: tabular)),
                            Text('due', style: TextStyle(color: pos.muted, fontSize: 12)),
                          ],
                        ),
                        onTap: () async {
                          final ok = await openOrderInPos(context, ref, toInt(o['id']) ?? 0);
                          if (ok && context.mounted) Navigator.of(context).pop();
                        },
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }
}
