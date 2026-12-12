import '../../printing/receipt_print_button.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../pos/pos_actions.dart';
import 'orders_screen.dart';

bool orderAbility(Map<String, dynamic> order, String ability) =>
    (order['abilities'] as Map?)?[ability] == true;
List<Map<String, dynamic>> orderRecords(Object? value) => [
  for (final item in value as List? ?? const [])
    Map<String, dynamic>.from(item as Map),
];

Future<bool> confirmOrderAction(
  BuildContext context,
  String title,
  String message,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    ) ??
    false;

class OrderRefundSection extends ConsumerWidget {
  const OrderRefundSection({
    super.key,
    required this.order,
    required this.onChanged,
  });
  final Map<String, dynamic> order;
  final VoidCallback onChanged;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final money = ref.watch(currencyProvider);
    final refunds = orderRecords(order['refunds']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelSection(
          title: 'Refund & Return',
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Return items',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    orderAbility(order, 'refund')
                        ? 'Choose quantities and their condition. Resellable items return to stock.'
                        : 'No return action is available for this order or your role.',
                    style: TextStyle(color: Pos.of(context).muted),
                  ),
                  if (orderAbility(order, 'refund')) ...[
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: () => showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        useSafeArea: true,
                        builder: (_) => RefundOrderSheet(
                          order: order,
                          onChanged: onChanged,
                        ),
                      ),
                      icon: const Icon(Icons.undo),
                      label: const Text('Start a return'),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        PanelSection(
          title: 'Refund history',
          children: [
            if (refunds.isEmpty)
              const Padding(
                padding: EdgeInsets.all(20),
                child: Text('No refunds recorded.'),
              ),
            for (final refund in refunds)
              ListTile(
                title: Text(shortDate(refund['created_at']?.toString())),
                subtitle: Text(money.format(toDouble(refund['total']))),
                trailing: ReceiptPrintButton(
                  orderId: toInt(order['id'])!,
                  refundId: toInt(refund['id'])!,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class RefundOrderSheet extends ConsumerStatefulWidget {
  const RefundOrderSheet({
    super.key,
    required this.order,
    required this.onChanged,
  });
  final Map<String, dynamic> order;
  final VoidCallback onChanged;
  @override
  ConsumerState<RefundOrderSheet> createState() => _RefundOrderSheetState();
}

class _RefundOrderSheetState extends ConsumerState<RefundOrderSheet> {
  final _form = GlobalKey<FormState>();
  final _selected = <int, double>{};
  final _conditions = <int, String>{};
  final _notes = <int, String>{};
  String? _method;
  bool _shipping = false;
  bool _busy = false;
  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    if (_selected.isEmpty || _method == null) {
      showMessage(context, 'Select items and a refund payment type.');
      return;
    }
    setState(() => _busy = true);
    try {
      final money = ref.read(currencyProvider);
      final lines = orderRecords(widget.order['products']);
      final total =
          lines.fold<double>(
            0,
            (sum, line) =>
                sum +
                (_selected[toInt(line['id'])] ?? 0) *
                    toDouble(line['unit_price']),
          ) +
          (_shipping ? toDouble(widget.order['shipping']) : 0);
      if (!await confirmOrderAction(
        context,
        'Confirm refund?',
        'Refund ${money.format(total)} for the selected items? Stock and the order will be updated.',
      )) {
        return;
      }
      final result = await ref.read(apiProvider).post<Map>(
        'orders/${widget.order['id']}/refund',
        {
          'products': [
            for (final entry in _selected.entries)
              {
                'id': entry.key,
                'quantity': entry.value,
                'condition': _conditions[entry.key] ?? 'unspoiled',
                'description': _notes[entry.key] ?? '',
              },
          ],
          'payment': {'identifier': _method},
          'refund_shipping': _shipping,
        },
      );
      widget.onChanged();
      if (mounted) {
        showMessage(context, 'Refund saved.');
        await autoPrintReceipt(
          context,
          ref,
          orderId: toInt(widget.order['id'])!,
          refundId: toInt(result['data']?['orderRefund']?['id']),
        );
      }
      if (mounted) {
        Navigator.pop(context);
      }
    } catch (error) {
      if (mounted) showMessage(context, errorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final money = ref.watch(currencyProvider);
    final lines = orderRecords(
      widget.order['products'],
    ).where((line) => toDouble(line['quantity']) > 0).toList();
    return PopScope(
      canPop: !_busy,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Return items',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 6),
              Text(
                'Choose what is being returned.',
                style: TextStyle(color: pos.muted),
              ),
              for (final line in lines) ...[
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(line['name'].toString()),
                  subtitle: Text(
                    '${line['quantity']} available · ${money.format(toDouble(line['unit_price']))} each',
                  ),
                  value: _selected.containsKey(toInt(line['id'])),
                  onChanged: _busy
                      ? null
                      : (checked) => setState(() {
                          final id = toInt(line['id'])!;
                          if (checked == true) {
                            _selected[id] = math.min(
                              1,
                              toDouble(line['quantity']),
                            );
                          } else {
                            _selected.remove(id);
                          }
                        }),
                ),
                if (_selected.containsKey(toInt(line['id']))) ...[
                  TextFormField(
                    key: ValueKey('refund-quantity-${line['id']}'),
                    initialValue: _selected[toInt(line['id'])].toString(),
                    enabled: !_busy,
                    decoration: const InputDecoration(
                      labelText: 'Quantity to return',
                    ),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    validator: (value) {
                      final quantity = double.tryParse(value ?? '');
                      return quantity == null ||
                              !quantity.isFinite ||
                              quantity <= 0 ||
                              quantity > toDouble(line['quantity'])
                          ? 'Enter a quantity up to ${line['quantity']}.'
                          : null;
                    },
                    onChanged: (value) => _selected[toInt(line['id'])!] =
                        double.tryParse(value) ?? 0,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _conditions[toInt(line['id'])] ?? 'unspoiled',
                    decoration: const InputDecoration(
                      labelText: 'Return condition',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'unspoiled',
                        child: Text('Resellable — return to stock'),
                      ),
                      DropdownMenuItem(
                        value: 'damaged',
                        child: Text('Damaged — do not restock'),
                      ),
                    ],
                    isExpanded: true,
                    onChanged: _busy
                        ? null
                        : (value) => _conditions[toInt(line['id'])!] = value!,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    enabled: !_busy,
                    maxLength: 1000,
                    decoration: const InputDecoration(
                      labelText: 'Return note (optional)',
                    ),
                    onChanged: (value) => _notes[toInt(line['id'])!] = value,
                  ),
                ],
              ],
              if (toDouble(widget.order['shipping']) > 0)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Refund delivery charge'),
                  subtitle: Text(
                    money.format(toDouble(widget.order['shipping'])),
                  ),
                  value: _shipping,
                  onChanged: _busy
                      ? null
                      : (value) => setState(() => _shipping = value),
                ),
              PaymentMethodField(
                value: _method,
                onChanged: _busy
                    ? null
                    : (value) => setState(() => _method = value),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _busy ? null : _submit,
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.undo),
                label: const Text('Review refund'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class PaymentMethodField extends ConsumerWidget {
  const PaymentMethodField({
    super.key,
    required this.value,
    required this.onChanged,
  });
  final String? value;
  final ValueChanged<String?>? onChanged;
  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(paymentTypesProvider)
      .when(
        loading: () => const LinearProgressIndicator(),
        error: (error, _) => Column(
          children: [
            Text(errorText(error)),
            TextButton(
              onPressed: () => ref.invalidate(paymentTypesProvider),
              child: const Text('Retry payment types'),
            ),
          ],
        ),
        data: (types) => DropdownButtonFormField<String>(
          initialValue: value,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Payment type'),
          items: [
            for (final type in types.where((type) => !type.customerAccount))
              DropdownMenuItem(value: type.identifier, child: Text(type.label)),
          ],
          validator: (value) => value == null ? 'Choose a payment type.' : null,
          onChanged: onChanged,
        ),
      );
}

class OrderInstallmentsSection extends ConsumerStatefulWidget {
  const OrderInstallmentsSection({
    super.key,
    required this.order,
    required this.onChanged,
  });
  final Map<String, dynamic> order;
  final VoidCallback onChanged;
  @override
  ConsumerState<OrderInstallmentsSection> createState() =>
      _OrderInstallmentsSectionState();
}

class _OrderInstallmentsSectionState
    extends ConsumerState<OrderInstallmentsSection> {
  bool _busy = false;
  Future<void> _edit([Map<String, dynamic>? entry]) async {
    final records = orderRecords(widget.order['instalments']);
    final available =
        toDouble(widget.order['total']) -
        records
            .where((record) => record['id'] != entry?['id'])
            .fold<double>(0, (sum, record) => sum + toDouble(record['amount']));
    final data = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => InstallmentForm(entry: entry, available: available),
    );
    if (data == null || !mounted) return;
    await _perform(
      'Save installment?',
      'Save this date and amount to the payment schedule?',
      () => entry == null
          ? ref.read(apiProvider).post(
              'orders/${widget.order['id']}/instalments',
              {'instalment': data},
            )
          : ref.read(apiProvider).put(
              'orders/${widget.order['id']}/instalments/${entry['id']}',
              {'instalment': data},
            ),
    );
  }

  Future<void> _perform(
    String title,
    String message,
    Future<dynamic> Function() action,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (!await confirmOrderAction(context, title, message)) return;
      final result = await action();
      widget.onChanged();
      if (mounted) showMessage(context, 'Installment updated.');
      if (mounted && result is Map) {
        await autoPrintReceipt(
          context,
          ref,
          orderId: toInt(widget.order['id'])!,
          paymentId: toInt(result['data']?['payment']?['id']),
        );
      }
    } catch (error) {
      if (mounted) showMessage(context, errorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pay(Map<String, dynamic> entry) async {
    String? method;
    final selected = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Pay installment'),
        content: PaymentMethodField(
          value: null,
          onChanged: (value) => method = value,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (method != null) Navigator.pop(context, method);
            },
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    if (selected == null || !mounted) return;
    await _perform(
      'Confirm payment?',
      'Take ${ref.read(currencyProvider).format(toDouble(entry['amount']))} for this installment?',
      () => ref.read(apiProvider).post(
        'orders/${widget.order['id']}/instalments/${entry['id']}/pay',
        {'payment_type': selected},
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final money = ref.watch(currencyProvider);
    final records = orderRecords(widget.order['instalments']);
    final scheduled = records.fold<double>(
      0,
      (sum, record) => sum + toDouble(record['amount']),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelSection(
          title: 'Payment schedule',
          children: [
            ValueRow(
              label: 'Order total',
              value: money.format(toDouble(widget.order['total'])),
            ),
            ValueRow(label: 'Scheduled', value: money.format(scheduled)),
            ValueRow(
              label: 'Remaining to schedule',
              value: money.format(
                math.max(0, toDouble(widget.order['total']) - scheduled),
              ),
            ),
          ],
        ),
        if (orderAbility(widget.order, 'create_instalment'))
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                onPressed: _busy || scheduled >= toDouble(widget.order['total'])
                    ? null
                    : _edit,
                icon: const Icon(Icons.add),
                label: const Text('Add installment'),
              ),
            ),
          ),
        PanelSection(
          title: 'Installments',
          children: [
            if (records.isEmpty)
              Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  'No installments scheduled.',
                  style: TextStyle(color: pos.muted),
                ),
              ),
            for (final entry in records)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Icon(Icons.event_outlined, color: pos.muted),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entry['date']
                                .toString()
                                .split(' ')
                                .first
                                .split('T')
                                .first,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 6),
                          StatusPill(
                            status: entry['paid'] == true ? 'paid' : 'unpaid',
                            label: entry['paid'] == true ? 'Paid' : 'Unpaid',
                          ),
                        ],
                      ),
                    ),
                    Text(
                      money.format(toDouble(entry['amount'])),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontFeatures: tabular,
                      ),
                    ),
                    if (entry['paid'] == true && entry['payment_id'] != null)
                      ReceiptPrintButton(
                        orderId: toInt(widget.order['id'])!,
                        paymentId: toInt(entry['payment_id'])!,
                      ),
                    if (entry['paid'] != true &&
                        (orderAbility(widget.order, 'update_instalment') ||
                            orderAbility(widget.order, 'delete_instalment')))
                      PopupMenuButton<String>(
                        enabled: !_busy,
                        tooltip: 'Installment actions',
                        onSelected: (action) {
                          if (action == 'edit') _edit(entry);
                          if (action == 'pay') _pay(entry);
                          if (action == 'delete') {
                            _perform(
                              'Delete installment?',
                              'Remove this unpaid installment from the schedule?',
                              () => ref
                                  .read(apiProvider)
                                  .delete(
                                    'orders/${widget.order['id']}/instalments/${entry['id']}',
                                  ),
                            );
                          }
                        },
                        itemBuilder: (_) => [
                          if (orderAbility(widget.order, 'update_instalment'))
                            const PopupMenuItem(
                              value: 'pay',
                              child: Text('Take payment'),
                            ),
                          if (orderAbility(widget.order, 'update_instalment'))
                            const PopupMenuItem(
                              value: 'edit',
                              child: Text('Edit'),
                            ),
                          if (orderAbility(widget.order, 'delete_instalment'))
                            const PopupMenuItem(
                              value: 'delete',
                              child: Text('Delete'),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class InstallmentForm extends StatefulWidget {
  const InstallmentForm({super.key, this.entry, required this.available});
  final Map<String, dynamic>? entry;
  final double available;
  @override
  State<InstallmentForm> createState() => _InstallmentFormState();
}

class _InstallmentFormState extends State<InstallmentForm> {
  final _form = GlobalKey<FormState>();
  late final _amount = TextEditingController(
    text: toDouble(
      widget.entry?['amount'] ?? math.max(0, widget.available),
    ).toStringAsFixed(2),
  );
  late DateTime _date =
      DateTime.tryParse(widget.entry?['date']?.toString() ?? '') ??
      DateTime.now();
  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(
      20,
      20,
      20,
      24 + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.entry == null ? 'Add installment' : 'Edit installment',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 20),
          OutlinedButton.icon(
            onPressed: () async {
              final date = await showDatePicker(
                context: context,
                initialDate: _date,
                firstDate: DateTime(2000),
                lastDate: DateTime(2100),
              );
              if (date != null) setState(() => _date = date);
            },
            icon: const Icon(Icons.event_outlined),
            label: Text('Due ${_date.toIso8601String().split('T').first}'),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _amount,
            decoration: const InputDecoration(labelText: 'Installment amount'),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            validator: (value) {
              final amount = double.tryParse(value ?? '');
              return amount == null ||
                      !amount.isFinite ||
                      amount <= 0 ||
                      amount > widget.available
                  ? 'Enter an amount within the unscheduled balance.'
                  : null;
            },
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () {
              if (_form.currentState!.validate()) {
                Navigator.pop(context, {
                  'date': _date.toIso8601String().split('T').first,
                  'amount': double.parse(_amount.text),
                });
              }
            },
            child: const Text('Review installment'),
          ),
        ],
      ),
    ),
  );
}
