import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import 'addons_sheet.dart';
import 'free_item_sheet.dart';
import 'pay_sheet.dart';
import 'pos_actions.dart';
import 'pos_models.dart';
import 'pos_screen.dart';

/// The cart as a full-height sheet on phones.
Future<void> showCartSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => const FractionallySizedBox(heightFactor: 0.94, child: CartView(inSheet: true)),
  );
}

/// The order being rung up: lines, total, Hold and Pay.
class CartView extends ConsumerStatefulWidget {
  const CartView({super.key, this.inSheet = false});

  final bool inSheet;

  @override
  ConsumerState<CartView> createState() => _CartViewState();
}

class _CartViewState extends ConsumerState<CartView> {
  bool _busy = false;

  Future<void> _hold() async {
    final cart = ref.read(cartProvider);
    final title = await showDialog<String>(context: context, builder: (_) => _HoldDialog(initial: cart.orderCode));
    if (title == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final result = await submitCart(ref, hold: true, title: title);
      if (!mounted) return;
      if (widget.inSheet) Navigator.of(context).pop();
      showMessage(context, 'Order ${result.code} is on hold. Find it under Open orders.');
    } catch (error) {
      if (mounted) showMessage(context, ApiException.from(error).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pay() async {
    final done = await showPaySheet(context);
    if (done == true && mounted && widget.inSheet) Navigator.of(context).pop();
  }

  Future<void> _clear() async {
    final cart = ref.read(cartProvider);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(cart.orderId == null ? 'Clear this order?' : 'Stop editing ${cart.orderCode}?'),
        content: Text(cart.orderId == null ? 'All items are removed from the order.' : 'Your changes are dropped. The saved order stays as it was.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Keep it')),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(cart.orderId == null ? 'Clear' : 'Stop editing', style: TextStyle(color: Pos.of(context).danger)),
          ),
        ],
      ),
    );
    if (ok == true) {
      ref.read(cartProvider.notifier).clear();
      if (mounted && widget.inSheet) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final cart = ref.watch(cartProvider);
    final money = ref.watch(currencyProvider);
    final session = ref.watch(appProvider.select((s) => s.session))!;
    final canHold = cart.orderId == null || cart.paidBefore == 0;
    final canPay = session.can('devlynq.make-payment.orders');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16, widget.inSheet ? 0 : 14, 12, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(cart.orderCode == null ? 'Order' : 'Order ${cart.orderCode}', style: Theme.of(context).textTheme.titleLarge),
                    Text(
                      cart.isEmpty ? 'No items' : '${_qty(cart.count)} ${cart.count == 1 ? 'item' : 'items'}',
                      style: TextStyle(color: pos.muted, fontSize: 13),
                    ),
                  ],
                ),
              ),
              _CustomerChip(name: cart.customerName),
            ],
          ),
        ),
        Divider(height: 1, color: pos.hairline),
        Expanded(
          child: cart.isEmpty
              ? MessageView(icon: Icons.add_shopping_cart_outlined, title: 'Tap a product to add it', body: widget.inSheet ? null : 'Items show here as you add them.')
              : ListView.separated(
                  padding: EdgeInsets.zero,
                  itemCount: cart.lines.length,
                  separatorBuilder: (_, _) => Divider(height: 1, color: pos.softHairline, indent: 16),
                  itemBuilder: (context, i) => _CartLineRow(line: cart.lines[i]),
                ),
        ),
        Container(
          decoration: BoxDecoration(border: Border(top: BorderSide(color: pos.hairline))),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: SafeArea(
            top: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (cart.paidBefore > 0) ...[
                  Row(
                    children: [
                      Text('Order total', style: TextStyle(color: pos.muted)),
                      const Spacer(),
                      Text(money.format(cart.total), style: TextStyle(color: pos.muted, fontFeatures: tabular)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Text('Paid already', style: TextStyle(color: pos.muted)),
                      const Spacer(),
                      Text('-${money.format(cart.paidBefore)}', style: TextStyle(color: pos.positive, fontFeatures: tabular)),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(cart.paidBefore > 0 ? 'Due' : 'Total', style: TextStyle(color: pos.muted, fontWeight: FontWeight.w600)),
                    const Spacer(),
                    Text(
                      money.format(cart.due),
                      style: TextStyle(fontSize: 34, height: 1, fontWeight: FontWeight.w700, letterSpacing: -0.6, color: pos.ink, fontFeatures: tabular),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    if (canHold)
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: cart.isEmpty || _busy ? null : _hold,
                          icon: const Icon(Icons.pause_circle_outline, size: 20),
                          label: const Text('Hold'),
                        ),
                      ),
                    if (canHold) const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: cart.isEmpty && cart.orderId == null || _busy ? null : _clear,
                        style: OutlinedButton.styleFrom(foregroundColor: pos.danger),
                        icon: const Icon(Icons.delete_outline, size: 20),
                        label: Text(cart.orderId == null ? 'Clear' : 'Stop editing'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 64,
                  child: FilledButton(
                    onPressed: cart.isEmpty || _busy || !canPay ? null : _pay,
                    child: _busy
                        ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: pos.accentInk))
                        : Text(canPay ? 'Pay ${money.format(cart.due)}' : 'You can\'t take payments', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, fontFeatures: tabular)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  static String _qty(double q) => q == q.roundToDouble() ? q.toStringAsFixed(0) : q.toStringAsFixed(1);
}

class _CartLineRow extends ConsumerWidget {
  const _CartLineRow({required this.line});

  final CartLine line;

  Future<void> _editAddons(BuildContext context, WidgetRef ref) async {
    final groups = await addonGroupsForId(ref, line.productId, context: context);
    if (groups == null || !context.mounted) return;
    if (groups.isEmpty) {
      showMessage(context, '${line.name} has no add-ons.');
      return;
    }
    final picked = await showAddonsSheet(
      context,
      title: line.unit.name.isEmpty ? line.name : '${line.name} · ${line.unit.name}',
      groups: groups,
      current: line.addons,
      editing: true,
    );
    if (picked != null) ref.read(cartProvider.notifier).setAddons(line.key, picked);
  }

  Future<void> _editFree(BuildContext context, WidgetRef ref) async {
    final choice = await showFreeItemSheet(context, line: line);
    if (choice != null) ref.read(cartProvider.notifier).makeFree(line.key, choice.reason, quantity: choice.quantity);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pos = Pos.of(context);
    final money = ref.watch(currencyProvider);
    final cart = ref.read(cartProvider.notifier);
    final addonsOn = ref.watch(appProvider.select((s) => s.session?.addonsOn == true));
    final freeOn = ref.watch(appProvider.select((s) => s.session?.freeItemsOn == true));
    return Dismissible(
      key: ValueKey(line.key),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => cart.remove(line.key),
      background: Container(
        color: pos.danger.withValues(alpha: 0.14),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: Icon(Icons.delete_outline, color: pos.danger),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(padding: const EdgeInsets.only(top: 2), child: Sticker(categoryId: line.categoryId, label: ref.watch(categoryNamesProvider)[line.categoryId] ?? line.name, size: 26)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(line.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  if (line.isFree)
                    InkWell(
                      onTap: () => _editFree(context, ref),
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(
                          '${freeReasons[line.freeReason] ?? 'Free'} · Free (was ${money.format(line.price)})',
                          style: TextStyle(color: pos.positive, fontSize: 13, fontWeight: FontWeight.w700, fontFeatures: tabular),
                        ),
                      ),
                    )
                  else
                    Text(
                      '${line.unit.name.isEmpty ? '' : '${line.unit.name} · '}${money.format(line.price)} each',
                      style: TextStyle(color: pos.muted, fontSize: 13, fontFeatures: tabular),
                    ),
                  if (line.addons.isNotEmpty || addonsOn)
                    InkWell(
                      onTap: addonsOn ? () => _editAddons(context, ref) : null,
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text(
                          line.addons.isEmpty ? '+ Add-ons' : line.addons.map((a) => a.label).join(' · '),
                          style: TextStyle(color: pos.accent, fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  if (freeOn && !line.isFree && line.quantity >= 1)
                    InkWell(
                      onTap: () => _editFree(context, ref),
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text('Make free', style: TextStyle(color: pos.accent, fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                    ),
                  const SizedBox(height: 8),
                  _Stepper(
                    value: line.quantity,
                    onMinus: () => cart.setQuantity(line.key, line.quantity - 1),
                    onPlus: () => cart.setQuantity(line.key, line.quantity + 1),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 76),
              child: Text(money.format(line.total), textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: tabular)),
            ),
          ],
        ),
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({required this.value, required this.onMinus, required this.onPlus});

  final double value;
  final VoidCallback onMinus;
  final VoidCallback onPlus;

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    Widget button(IconData icon, String label, VoidCallback onTap) => SizedBox(
          width: 44,
          height: 40,
          child: IconButton(
            tooltip: label,
            padding: EdgeInsets.zero,
            iconSize: 20,
            color: pos.ink,
            icon: Icon(icon),
            onPressed: onTap,
          ),
        );
    return Container(
      decoration: BoxDecoration(border: Border.all(color: pos.hairline), borderRadius: BorderRadius.circular(99)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          button(value <= 1 ? Icons.delete_outline : Icons.remove, value <= 1 ? 'Remove' : 'One less', onMinus),
          SizedBox(
            width: 34,
            child: Text(
              value == value.roundToDouble() ? value.toStringAsFixed(0) : value.toStringAsFixed(2),
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: tabular),
            ),
          ),
          button(Icons.add, 'One more', onPlus),
        ],
      ),
    );
  }
}

class _CustomerChip extends ConsumerWidget {
  const _CustomerChip({this.name});

  final String? name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pos = Pos.of(context);
    final canPick = ref.watch(appProvider.select((s) => s.session?.can('devlynq.read.customers') ?? false));
    return Material(
      color: Colors.transparent,
      shape: StadiumBorder(side: BorderSide(color: pos.hairline)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: canPick ? () => _pick(context, ref) : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.person_outline, size: 18, color: pos.muted),
              const SizedBox(width: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 150),
                child: Text(name == null || name!.isEmpty ? 'Walk-in' : name!, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w500)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pick(BuildContext context, WidgetRef ref) async {
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const FractionallySizedBox(heightFactor: 0.85, child: _CustomerPicker()),
    );
    if (picked == null) return;
    if (picked['id'] == null) {
      ref.read(cartProvider.notifier).setCustomer(null, null);
    } else {
      final name = '${picked['first_name'] ?? ''} ${picked['last_name'] ?? ''}'.trim();
      ref.read(cartProvider.notifier).setCustomer(toInt(picked['id']), name.isEmpty ? picked['username']?.toString() : name);
    }
  }
}

class _CustomerPicker extends ConsumerStatefulWidget {
  const _CustomerPicker();

  @override
  ConsumerState<_CustomerPicker> createState() => _CustomerPickerState();
}

class _CustomerPickerState extends ConsumerState<_CustomerPicker> {
  Timer? _debounce;
  List<Map<String, dynamic>> _results = const [];
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _search('');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _search(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 280), () async {
      setState(() {
        _busy = true;
        _error = null;
      });
      try {
        final list = await ref.read(apiProvider).post<List>('customers/search', {'search': value});
        if (mounted) setState(() => _results = [for (final c in list) Map<String, dynamic>.from(c as Map)]);
      } catch (error) {
        if (mounted) setState(() => _error = ApiException.from(error).message);
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final money = ref.watch(currencyProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Customer', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          TextField(
            autofocus: true,
            onChanged: _search,
            decoration: const InputDecoration(hintText: 'Name, phone or email', prefixIcon: Icon(Icons.search)),
          ),
          const SizedBox(height: 8),
          if (_busy) const LinearProgressIndicator(minHeight: 2),
          if (_error != null) Padding(padding: const EdgeInsets.all(12), child: Text(_error!, style: TextStyle(color: pos.danger))),
          Expanded(
            child: ListView(
              children: [
                ListTile(
                  leading: const Icon(Icons.storefront_outlined),
                  title: const Text('Walk-in customer'),
                  subtitle: Text('No customer on the order', style: TextStyle(color: pos.muted)),
                  onTap: () => Navigator.of(context).pop(<String, dynamic>{'id': null}),
                ),
                for (final c in _results.where((c) => c['username'] != 'walk-in'))
                  ListTile(
                    leading: const Icon(Icons.person_outline),
                    title: Text('${c['first_name'] ?? ''} ${c['last_name'] ?? ''}'.trim().isEmpty ? c['username'].toString() : '${c['first_name'] ?? ''} ${c['last_name'] ?? ''}'.trim()),
                    subtitle: Text(
                      [c['phone'], c['email']].where((v) => v != null && v.toString().isNotEmpty).join(' · '),
                      style: TextStyle(color: pos.muted),
                    ),
                    trailing: toDouble(c['account_amount']) > 0
                        ? Text(money.format(toDouble(c['account_amount'])), style: TextStyle(color: pos.positive, fontFeatures: tabular))
                        : null,
                    onTap: () => Navigator.of(context).pop(c),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HoldDialog extends StatefulWidget {
  const _HoldDialog({this.initial});

  final String? initial;

  @override
  State<_HoldDialog> createState() => _HoldDialogState();
}

class _HoldDialogState extends State<_HoldDialog> {
  final _title = TextEditingController();

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Hold this order'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Give it a name to find it again, like a table or the customer\'s name. You can leave it blank.'),
          const SizedBox(height: 14),
          TextField(
            controller: _title,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(hintText: 'Table 4, Maria…'),
            onSubmitted: (_) => Navigator.of(context).pop(_title.text),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(96, 44)),
          onPressed: () => Navigator.of(context).pop(_title.text),
          child: const Text('Hold'),
        ),
      ],
    );
  }
}
