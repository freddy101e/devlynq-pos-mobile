import '../../printing/receipt_print_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../printing/printer.dart';
import '../../widgets/common.dart';
import '../pos/addons.dart';
import '../pos/open_orders_sheet.dart';
import '../pos/pos_actions.dart';
import '../pos/pos_models.dart';
import '../pos/pos_screen.dart';
import 'order_history.dart';
import 'order_workflows.dart';
import 'orders_screen.dart';

final orderDetailProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, int>((ref, id) async {
      return Map<String, dynamic>.from(
        await ref.watch(apiProvider).get<Map>('orders/$id'),
      );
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
    if (payment == null || !mounted) return;
    if (!await confirmOrderAction(
      context,
      'Confirm payment?',
      'Save this payment to the order?',
    )) {
      return;
    }
    await _run(() async {
      final result = await ref
          .read(apiProvider)
          .post<Map>('orders/${widget.orderId}/payments', payment);
      if (mounted) {
        await autoPrintReceipt(
          context,
          ref,
          orderId: widget.orderId,
          paymentId: toInt(result['data']?['orderPayment']?['id']),
        );
      }
    }, 'Payment saved.');
  }

  Future<void> _void() async {
    final reason = await askVoidReason(context);
    if (reason == null) return;
    await _run(
      () => ref.read(apiProvider).post('orders/${widget.orderId}/void', {
        'reason': reason,
      }),
      'The order was voided.',
    );
  }

  Future<void> _openInPos() async {
    final ok = await openOrderInPos(context, ref, widget.orderId);
    if (ok && mounted) {
      Navigator.of(
        context,
      ).pushReplacement(MaterialPageRoute(builder: (_) => const PosScreen()));
    }
  }

  void _refreshOrder() {
    if (!mounted) return;
    _changed = true;
    ref.read(salesVersionProvider.notifier).bump();
    ref.invalidate(orderDetailProvider(widget.orderId));
    ref.invalidate(orderHistoryProvider(widget.orderId));
  }

  Widget _page(Widget child) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
    children: [child],
  );

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final money = ref.watch(currencyProvider);
    final session = ref.watch(appProvider.select((state) => state.session))!;
    final data = ref.watch(orderDetailProvider(widget.orderId));
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: DefaultTabController(
        length: 5,
        child: Scaffold(
          appBar: AppBar(
            title: Text(data.value?['code']?.toString() ?? 'Order'),
            actions: [
              if (data.value != null &&
                  session.can('devlynq.void.orders') &&
                  ![
                    'order_void',
                    'refunded',
                  ].contains(data.value!['payment_status']))
                PopupMenuButton<String>(
                  tooltip: 'Order actions',
                  onSelected: (_) => _void(),
                  enabled: !_busy,
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'void',
                      child: Text(
                        'Void order',
                        style: TextStyle(color: pos.danger),
                      ),
                    ),
                  ],
                ),
            ],
          ),
          body: data.when(
            loading: () => const LoadingView(),
            error: (error, _) =>
                MessageView.error(error, onRetry: _refreshOrder),
            data: (order) {
              final status = order['payment_status'].toString();
              final due = toDouble(order['due']);
              final canEdit = order['can_edit'] == true && session.has('pos');
              final canPay =
                  due > 0 &&
                  status != 'hold' &&
                  session.can('devlynq.make-payment.orders');
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                    child: OrderSummaryCard(order: order, money: money),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (canEdit)
                          FilledButton.icon(
                            onPressed: _busy ? null : _openInPos,
                            icon: const Icon(
                              Icons.point_of_sale_outlined,
                              size: 18,
                            ),
                            label: const Text('Open in POS'),
                          ),
                        if (canPay)
                          FilledButton.icon(
                            onPressed: _busy ? null : () => _takePayment(order),
                            icon: const Icon(Icons.payments_outlined, size: 18),
                            label: const Text('Take payment'),
                          ),
                        if (printingSupported)
                          OutlinedButton.icon(
                            onPressed: _busy
                                ? null
                                : () => _run(
                                    () => ref
                                        .read(printerProvider.notifier)
                                        .printOrder(widget.orderId, barista: false),
                                    'Receipt sent to the printer.',
                                  ),
                            icon: const Icon(Icons.print_outlined, size: 18),
                            label: const Text('Print'),
                          ),
                      ],
                    ),
                  ),
                  TabBar(
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    labelColor: pos.accent,
                    unselectedLabelColor: pos.muted,
                    indicatorColor: pos.accent,
                    dividerColor: pos.hairline,
                    tabs: const [
                      Tab(text: 'Details'),
                      Tab(text: 'Payments'),
                      Tab(text: 'Returns'),
                      Tab(text: 'Installments'),
                      Tab(text: 'History'),
                    ],
                  ),
                  Expanded(
                    child: TabBarView(
                      children: [
                        _page(OrderDetailsBody(order: order, money: money)),
                        _page(OrderPaymentsBody(order: order, money: money)),
                        _page(
                          OrderRefundSection(
                            order: order,
                            onChanged: _refreshOrder,
                          ),
                        ),
                        _page(
                          OrderInstallmentsSection(
                            order: order,
                            onChanged: _refreshOrder,
                          ),
                        ),
                        _page(OrderHistoryBody(orderId: widget.orderId)),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class OrderSummaryCard extends StatelessWidget {
  const OrderSummaryCard({super.key, required this.order, required this.money});
  final Map<String, dynamic> order;
  final Currency money;
  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: pos.panel,
        borderRadius: BorderRadius.circular(pos.radius),
        border: Border.all(color: pos.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StatusPill(
                status: order['payment_status'].toString(),
                label: order['status_label'].toString(),
              ),
              if ((toInt(order['edit_count']) ?? 0) > 0)
                EditedMark(count: toInt(order['edit_count'])!),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Created ${shortDate(order['created_at']?.toString())}',
            style: TextStyle(color: pos.muted, fontSize: 12),
          ),
          if (order['paid_at'] != null)
            Text(
              'Paid ${shortDate(order['paid_at']?.toString())}',
              style: TextStyle(color: pos.muted, fontSize: 12),
            ),
          if (loyaltyCardAnswers.containsKey(order['loyalty_card_status']))
            Text(
              'Loyalty card: ${loyaltyCardAnswers[order['loyalty_card_status']]}',
              style: TextStyle(color: pos.muted, fontSize: 12),
            ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final metrics = [
                ('Total', toDouble(order['total'])),
                ('Paid', toDouble(order['tendered'])),
                ('Due', toDouble(order['due'])),
              ];
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final metric in metrics)
                    SizedBox(
                      width: (constraints.maxWidth - 24) / 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            metric.$1,
                            style: TextStyle(color: pos.muted, fontSize: 12),
                          ),
                          const SizedBox(height: 4),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              money.format(metric.$2),
                              style: TextStyle(
                                fontSize: 23,
                                fontWeight: FontWeight.w700,
                                color: pos.ink,
                                fontFeatures: tabular,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class OrderDetailsBody extends StatelessWidget {
  const OrderDetailsBody({super.key, required this.order, required this.money});
  final Map<String, dynamic> order;
  final Currency money;
  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelSection(
          title: 'Order info',
          children: [
            ValueRow(
              label: 'Customer',
              value: order['customer']?.toString() ?? 'Walk-in',
            ),
            if (order['title']?.toString().isNotEmpty ?? false)
              ValueRow(
                label: 'Name or table',
                value: order['title'].toString(),
              ),
            ValueRow(
              label: 'Cashier',
              value: order['author']?.toString() ?? '—',
            ),
          ],
        ),
        PanelSection(
          title: 'Items',
          children: [
            for (final line in orderRecords(order['products']))
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: pos.accentTint,
                        borderRadius: BorderRadius.circular(pos.radiusSm),
                      ),
                      child: Icon(
                        Icons.local_cafe_outlined,
                        color: pos.accent,
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            line['name'].toString(),
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${line['quantity']} × ${money.format(toDouble(line['unit_price']))} · ${line['unit'] ?? ''}',
                            style: TextStyle(color: pos.muted, fontSize: 12),
                          ),
                          if ((line['addons'] as List? ?? const []).isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              '+ ${CartAddon.listFrom(line['addons']).map((a) => a.label).join(' · ')}',
                              style: TextStyle(color: pos.muted, fontSize: 12),
                            ),
                          ],
                          if (freeReasons.containsKey(line['complimentary_reason'])) ...[
                            const SizedBox(height: 2),
                            Text(
                              '${freeReasons[line['complimentary_reason']]} · Free',
                              style: TextStyle(color: pos.positive, fontSize: 12, fontWeight: FontWeight.w700),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      money.format(toDouble(line['total'])),
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontFeatures: tabular,
                      ),
                    ),
                  ],
                ),
              ),
            ValueRow(
              label: 'Subtotal',
              value: money.format(toDouble(order['subtotal'])),
            ),
            if (toDouble(order['discount']) > 0)
              ValueRow(
                label: 'Discount',
                value: '-${money.format(toDouble(order['discount']))}',
              ),
            if (toDouble(order['shipping']) > 0)
              ValueRow(
                label: 'Delivery',
                value: money.format(toDouble(order['shipping'])),
              ),
            if (toDouble(order['tax_value']) > 0)
              ValueRow(
                label: 'Tax',
                value: money.format(toDouble(order['tax_value'])),
              ),
            ValueRow(
              label: 'Total',
              value: money.format(toDouble(order['total'])),
              strong: true,
            ),
          ],
        ),
      ],
    );
  }
}

class OrderPaymentsBody extends StatelessWidget {
  const OrderPaymentsBody({
    super.key,
    required this.order,
    required this.money,
  });
  final Map<String, dynamic> order;
  final Currency money;
  @override
  Widget build(BuildContext context) => PanelSection(
    title: 'Payment history',
    children: [
      if (orderRecords(order['payments']).isEmpty)
        const Padding(
          padding: EdgeInsets.all(20),
          child: Text('No payments recorded.'),
        ),
      for (final payment in orderRecords(order['payments']))
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(
                Icons.payments_outlined,
                color: Pos.of(context).muted,
                size: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      payment['label']?.toString() ??
                          payment['identifier']
                              .toString()
                              .replaceAll('-payment', '')
                              .replaceAll('-', ' '),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      shortDate(payment['created_at']?.toString()),
                      style: TextStyle(
                        color: Pos.of(context).muted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                money.format(toDouble(payment['value'])),
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontFeatures: tabular,
                ),
              ),
              ReceiptPrintButton(
                orderId: toInt(order['id'])!,
                paymentId: toInt(payment['id'])!,
              ),
            ],
          ),
        ),
      if (toDouble(order['change']) > 0)
        ValueRow(
          label: 'Change given',
          value: money.format(toDouble(order['change'])),
        ),
    ],
  );
}

class OrderHistoryBody extends ConsumerWidget {
  const OrderHistoryBody({super.key, required this.orderId});
  final int orderId;
  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(orderHistoryProvider(orderId))
      .when(
        loading: () =>
            const Padding(padding: EdgeInsets.all(32), child: LoadingView()),
        error: (error, _) => Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Text(errorText(error)),
              TextButton(
                onPressed: () => ref.invalidate(orderHistoryProvider(orderId)),
                child: const Text('Retry history'),
              ),
            ],
          ),
        ),
        data: (edits) => edits.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Text('This order has not been edited.'),
              )
            : OrderHistorySection(orderId: orderId),
      );
}

class _PayDueSheet extends ConsumerStatefulWidget {
  const _PayDueSheet({required this.due});

  final double due;

  @override
  ConsumerState<_PayDueSheet> createState() => _PayDueSheetState();
}

class _PayDueSheetState extends ConsumerState<_PayDueSheet> {
  late final _amount = TextEditingController(
    text: widget.due.toStringAsFixed(2),
  );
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
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Take payment', style: Theme.of(context).textTheme.titleLarge),
          Text(
            '${money.format(widget.due)} is due',
            style: TextStyle(color: pos.muted),
          ),
          const SizedBox(height: 16),
          types.when(
            loading: () => const LinearProgressIndicator(minHeight: 2),
            error: (e, _) =>
                Text(errorText(e), style: TextStyle(color: pos.danger)),
            data: (list) {
              _method ??= list
                  .where((t) => !t.customerAccount)
                  .firstOrNull
                  ?.identifier;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final t in list.where((t) => !t.customerAccount))
                    ChoiceChip(
                      label: Text(t.label),
                      selected: _method == t.identifier,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _method = t.identifier),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Amount'),
            style: const TextStyle(
              fontFeatures: tabular,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: () {
              final value =
                  double.tryParse(_amount.text.replaceAll(',', '.')) ?? 0;
              if (_method == null || value <= 0) {
                showMessage(
                  context,
                  'Choose a payment type and enter an amount.',
                );
                return;
              }
              Navigator.of(
                context,
              ).pop({'identifier': _method, 'value': value});
            },
            child: const Text('Save payment'),
          ),
        ],
      ),
    );
  }
}
