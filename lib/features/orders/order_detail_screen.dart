import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../printing/printer.dart';
import '../../widgets/common.dart';
import '../pos/open_orders_sheet.dart';
import '../pos/pos_actions.dart';
import '../pos/pos_screen.dart';
import 'order_history.dart';
import 'orders_screen.dart';

final orderDetailProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, int>((ref, id) async {
  return Map<String, dynamic>.from(await ref.watch(apiProvider).get<Map>('orders/$id'));
});

/// One order, laid out like its receipt, with what can be done next.
class OrderDetailScreen extends ConsumerStatefulWidget {
  const OrderDetailScreen({super.key, required this.orderId});

  final int orderId;

  @override
  ConsumerState<OrderDetailScreen> createState() => _OrderDetailScreenState();
}

class _OrderDetailScreenState extends ConsumerState<OrderDetailScreen> {
  bool _busy = false;
  bool _changed = false;

  Future<void> _run(Future<void> Function() action, String done) async {
    setState(() => _busy = true);
    try {
      await action();
      _changed = true;
      ref.read(salesVersionProvider.notifier).bump();
      ref.invalidate(orderDetailProvider(widget.orderId));
      ref.invalidate(orderHistoryProvider(widget.orderId));
      if (mounted) showMessage(context, done);
    } catch (error) {
      if (mounted) showMessage(context, errorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _takePayment(Map<String, dynamic> order) async {
    final payment = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _PayDueSheet(due: toDouble(order['due'])),
    );
    if (payment == null) return;
    await _run(() => ref.read(apiProvider).post('orders/${widget.orderId}/payments', payment), 'Payment saved.');
  }

  Future<void> _void() async {
    final reason = await askVoidReason(context);
    if (reason == null) return;
    await _run(() => ref.read(apiProvider).post('orders/${widget.orderId}/void', {'reason': reason}), 'The order was voided.');
  }

  Future<void> _openInPos() async {
    final ok = await openOrderInPos(context, ref, widget.orderId);
    if (ok && mounted) {
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const PosScreen()));
    }
  }

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final money = ref.watch(currencyProvider);
    final session = ref.watch(appProvider.select((s) => s.session))!;
    final data = ref.watch(orderDetailProvider(widget.orderId));

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        appBar: AppBar(title: Text(data.value?['code']?.toString() ?? 'Order')),
        body: data.when(
          loading: () => const LoadingView(),
          error: (e, _) => MessageView.error(e, onRetry: () {
            ref.invalidate(orderDetailProvider(widget.orderId));
            ref.invalidate(orderHistoryProvider(widget.orderId));
          }),
          data: (o) {
            final due = toDouble(o['due']);
            final products = [for (final p in (o['products'] as List? ?? const [])) Map<String, dynamic>.from(p as Map)];
            final payments = [for (final p in (o['payments'] as List? ?? const [])) Map<String, dynamic>.from(p as Map)];
            final status = o['payment_status'].toString();
            final canEdit = o['can_edit'] == true && session.has('pos');
            final canPay = due > 0 && status != 'hold' && session.can('devlynq.make-payment.orders');
            final canVoid = session.can('devlynq.void.orders') && !['order_void', 'refunded'].contains(status);

            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 32),
              children: [
                Row(
                  children: [
                    StatusPill(status: status, label: o['status_label'].toString()),
                    const Spacer(),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text('Created ${shortDate(o['created_at']?.toString())}', style: TextStyle(color: pos.muted)),
                        // When the order was fully paid, which can be a later day than it was created.
                        if (o['paid_at'] != null) Text('Paid ${shortDate(o['paid_at']?.toString())}', style: TextStyle(color: pos.muted)),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(due > 0 ? 'Due' : 'Total', style: TextStyle(color: pos.muted, fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(
                  money.format(due > 0 ? due : toDouble(o['total'])),
                  style: TextStyle(fontSize: 38, height: 1.05, fontWeight: FontWeight.w700, letterSpacing: -0.8, fontFeatures: tabular, color: pos.ink),
                ),
                if (due > 0) Text('of ${money.format(toDouble(o['total']))}', style: TextStyle(color: pos.muted, fontFeatures: tabular)),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (canEdit) FilledButton.icon(onPressed: _busy ? null : _openInPos, icon: const Icon(Icons.point_of_sale_outlined), label: const Text('Open in POS')),
                    if (canPay)
                      (canEdit ? OutlinedButton.icon : FilledButton.icon)(
                        onPressed: _busy ? null : () => _takePayment(o),
                        icon: const Icon(Icons.payments_outlined),
                        label: const Text('Take payment'),
                      ),
                    if (printingSupported)
                      OutlinedButton.icon(
                        onPressed: _busy ? null : () => _run(() => ref.read(printerProvider.notifier).printOrder(widget.orderId), 'Receipt sent to the printer.'),
                        icon: const Icon(Icons.print_outlined),
                        label: const Text('Print'),
                      ),
                    if (canVoid)
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(foregroundColor: pos.danger),
                        onPressed: _busy ? null : _void,
                        icon: const Icon(Icons.block),
                        label: const Text('Void'),
                      ),
                  ],
                ),
                PanelSection(
                  children: [
                    ValueRow(label: 'Customer', value: o['customer']?.toString() ?? 'Walk-in'),
                    if (o['title'] != null && o['title'].toString().isNotEmpty) ValueRow(label: 'Name', value: o['title'].toString()),
                    ValueRow(label: 'Cashier', value: o['author']?.toString() ?? '—'),
                  ],
                ),
                PanelSection(
                  title: 'Items',
                  children: [
                    for (final p in products)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Sticker(categoryId: toInt(p['category_id']), label: ref.watch(categoryNamesProvider)[toInt(p['category_id'])] ?? p['name']?.toString(), size: 26),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(p['name']?.toString() ?? '', style: const TextStyle(fontWeight: FontWeight.w600)),
                                  Text(
                                    '${_qty(toDouble(p['quantity']))} × ${money.format(toDouble(p['unit_price']))}${(p['unit']?.toString().isNotEmpty ?? false) ? ' · ${p['unit']}' : ''}',
                                    style: TextStyle(color: pos.muted, fontSize: 13, fontFeatures: tabular),
                                  ),
                                ],
                              ),
                            ),
                            Text(money.format(toDouble(p['total'])), style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: tabular)),
                          ],
                        ),
                      ),
                    ValueRow(label: 'Subtotal', value: money.format(toDouble(o['subtotal']))),
                    if (toDouble(o['discount']) > 0) ValueRow(label: 'Discount', value: '-${money.format(toDouble(o['discount']))}', valueColor: pos.positive),
                    if (toDouble(o['shipping']) > 0) ValueRow(label: 'Delivery', value: money.format(toDouble(o['shipping']))),
                    if (toDouble(o['tax_value']) > 0) ValueRow(label: 'Tax', value: money.format(toDouble(o['tax_value']))),
                    ValueRow(label: 'Total', value: money.format(toDouble(o['total'])), strong: true),
                  ],
                ),
                if (payments.isNotEmpty)
                  PanelSection(
                    title: 'Payments',
                    children: [
                      for (final p in payments)
                        ValueRow(label: '${p['identifier']} · ${shortDate(p['created_at']?.toString())}', value: money.format(toDouble(p['value']))),
                      if (toDouble(o['change']) > 0) ValueRow(label: 'Change given', value: money.format(toDouble(o['change']))),
                    ],
                  ),
                OrderHistorySection(orderId: widget.orderId),
              ],
            );
          },
        ),
      ),
    );
  }

  static String _qty(double q) => q == q.roundToDouble() ? q.toStringAsFixed(0) : q.toStringAsFixed(2);
}

class _PayDueSheet extends ConsumerStatefulWidget {
  const _PayDueSheet({required this.due});

  final double due;

  @override
  ConsumerState<_PayDueSheet> createState() => _PayDueSheetState();
}

class _PayDueSheetState extends ConsumerState<_PayDueSheet> {
  late final _amount = TextEditingController(text: widget.due.toStringAsFixed(2));
  String? _method;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final money = ref.watch(currencyProvider);
    final types = ref.watch(paymentTypesProvider);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Take payment', style: Theme.of(context).textTheme.titleLarge),
          Text('${money.format(widget.due)} is due', style: TextStyle(color: pos.muted)),
          const SizedBox(height: 16),
          types.when(
            loading: () => const LinearProgressIndicator(minHeight: 2),
            error: (e, _) => Text(errorText(e), style: TextStyle(color: pos.danger)),
            data: (list) {
              _method ??= list.where((t) => !t.customerAccount).firstOrNull?.identifier;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final t in list.where((t) => !t.customerAccount))
                    ChoiceChip(label: Text(t.label), selected: _method == t.identifier, showCheckmark: false, onSelected: (_) => setState(() => _method = t.identifier)),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Amount'),
            style: const TextStyle(fontFeatures: tabular, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: () {
              final value = double.tryParse(_amount.text.replaceAll(',', '.')) ?? 0;
              if (_method == null || value <= 0) {
                showMessage(context, 'Choose a payment type and enter an amount.');
                return;
              }
              Navigator.of(context).pop({'identifier': _method, 'value': value});
            },
            child: const Text('Save payment'),
          ),
        ],
      ),
    );
  }
}
