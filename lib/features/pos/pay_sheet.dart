import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../printing/printer.dart';
import '../../widgets/common.dart';
import 'pos_actions.dart';
import 'pos_models.dart';

/// Opens the payment screen. Returns true when the sale was saved.
Future<bool?> showPaySheet(BuildContext context) {
  return Navigator.of(context).push<bool>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => const PaySheet()));
}

class PaySheet extends ConsumerStatefulWidget {
  const PaySheet({super.key});

  @override
  ConsumerState<PaySheet> createState() => _PaySheetState();
}

class _PaySheetState extends ConsumerState<PaySheet> {
  PaymentType? _method;
  String _typed = '';
  final List<Map<String, dynamic>> _payments = [];
  bool _busy = false;
  String? _error;
  Widget? _done;

  double get _paidNow => _payments.fold(0, (s, p) => s + toDouble(p['value']));
  double get _entered => double.tryParse(_typed) ?? 0;

  void _key(String key) {
    HapticFeedback.selectionClick();
    setState(() {
      _error = null;
      if (key == '⌫') {
        if (_typed.isNotEmpty) _typed = _typed.substring(0, _typed.length - 1);
      } else if (key == '.') {
        if (!_typed.contains('.')) _typed = _typed.isEmpty ? '0.' : '$_typed.';
      } else {
        final parts = _typed.split('.');
        if (parts.length == 2 && parts[1].length >= 2) return;
        if (_typed == '0') _typed = '';
        if (_typed.length < 9) _typed += key;
      }
    });
  }

  void _set(double amount) => setState(() {
        _error = null;
        _typed = amount == amount.roundToDouble() ? amount.toStringAsFixed(0) : amount.toStringAsFixed(2);
      });

  void _addPayment(double remaining) {
    final method = _method;
    if (method == null) return;
    final value = _entered > 0 ? _entered : remaining;
    if (value <= 0) return;
    setState(() {
      _payments.add({'identifier': method.identifier, 'value': value, 'label': method.label});
      _typed = '';
    });
  }

  Future<void> _complete(Cart cart, Session session) async {
    final remaining = (cart.due - _paidNow).clamp(0, double.infinity).toDouble();
    final payments = [..._payments];
    if (_method != null && (_entered > 0 || (payments.isEmpty && remaining > 0))) {
      payments.add({'identifier': _method!.identifier, 'value': _entered > 0 ? _entered : remaining, 'label': _method!.label});
    }
    final total = payments.fold<double>(0, (s, p) => s + toDouble(p['value']));
    if (payments.isEmpty) {
      setState(() => _error = 'Choose how the customer pays.');
      return;
    }
    if (total + 0.004 < cart.due) {
      if (!session.allowPartial) {
        setState(() => _error = 'This store doesn\'t accept part payments. Take the full amount.');
        return;
      }
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Save as partly paid?'),
          content: Text('${ref.read(currencyProvider).format(cart.due - total)} will still be due on this order.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Go back')),
            FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(96, 44)), onPressed: () => Navigator.of(context).pop(true), child: const Text('Save')),
          ],
        ),
      );
      if (ok != true) return;
    } else if (session.loyaltyCardsOn && cart.loyaltyCard == null && cart.due > 0) {
      // Store Settings → Features → Rewards: a sale paid in full asks about the card once.
      final answer = await showLoyaltyCardDialog(context);
      if (answer == null || !mounted) return;
      ref.read(cartProvider.notifier).setLoyaltyCard(answer);
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final due = cart.due;
      final result = await submitCart(ref, payments: [for (final p in payments) {'identifier': p['identifier'], 'value': p['value']}]);
      if (!mounted) return;
      setState(() => _done = _SaleDone(result: result, tendered: total, due: due, onDone: () => Navigator.of(context).pop(true)));
    } catch (error) {
      if (mounted) setState(() => _error = ApiException.from(error).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_done != null) return _done!;
    final pos = Pos.of(context);
    final money = ref.watch(currencyProvider);
    final cart = ref.watch(cartProvider);
    final session = ref.watch(appProvider.select((s) => s.session))!;
    final types = ref.watch(paymentTypesProvider);

    final remaining = (cart.due - _paidNow).clamp(0, double.infinity).toDouble();
    final tendered = _paidNow + _entered;
    final change = tendered - cart.due;
    final wide = MediaQuery.sizeOf(context).width >= 760;

    final methods = types.when(
      loading: () => const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator(minHeight: 2)),
      error: (e, _) => Padding(padding: const EdgeInsets.all(12), child: Text(ApiException.from(e).message, style: TextStyle(color: pos.danger))),
      data: (list) {
        final usable = [for (final t in list) if (!t.customerAccount || cart.customerId != null) t];
        if (_method == null && usable.isNotEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _method == null) setState(() => _method = usable.first);
          });
        }
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final t in usable)
              _MethodPill(label: t.label, selected: _method?.identifier == t.identifier, onTap: () => setState(() => _method = t)),
          ],
        );
      },
    );

    final figure = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(change > 0.004 ? 'Change' : 'Due', style: TextStyle(color: pos.muted, fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Text(
          money.format(change > 0.004 ? change : (cart.due - tendered).clamp(0, double.infinity)),
          style: TextStyle(fontSize: 46, height: 1, fontWeight: FontWeight.w700, letterSpacing: -1, color: change > 0.004 ? pos.positive : pos.ink, fontFeatures: tabular),
        ),
        const SizedBox(height: 6),
        Text('Order total ${money.format(cart.due)}', style: TextStyle(color: pos.muted, fontFeatures: tabular)),
      ],
    );

    final entry = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_payments.isNotEmpty) ...[
          for (var i = 0; i < _payments.length; i++)
            Row(
              children: [
                Expanded(child: Text(_payments[i]['label'].toString(), style: const TextStyle(fontWeight: FontWeight.w600))),
                Text(money.format(toDouble(_payments[i]['value'])), style: const TextStyle(fontWeight: FontWeight.w600, fontFeatures: tabular)),
                IconButton(tooltip: 'Remove payment', icon: const Icon(Icons.close, size: 18), onPressed: () => setState(() => _payments.removeAt(i))),
              ],
            ),
          Divider(color: pos.softHairline),
        ],
        Container(
          height: 60,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(color: pos.ground, border: Border.all(color: pos.hairline), borderRadius: BorderRadius.circular(pos.radiusSm)),
          child: Row(
            children: [
              Text(_method?.label ?? 'Amount', style: TextStyle(color: pos.muted)),
              const Spacer(),
              Text(
                _typed.isEmpty ? money.format(remaining) : money.format(_entered),
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: _typed.isEmpty ? pos.muted : pos.ink, fontFeatures: tabular),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final amount in _quickAmounts(remaining))
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: OutlinedButton(onPressed: () => _set(amount), child: Text(amount == remaining ? 'Exact' : money.format(amount))),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _Numpad(onKey: _key),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: _method == null || remaining <= 0 ? null : () => _addPayment(remaining),
          icon: const Icon(Icons.call_split, size: 18),
          label: const Text('Split: add this payment and take another'),
        ),
      ],
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Payment'),
        leading: IconButton(tooltip: 'Back to the order', icon: const Icon(Icons.close), onPressed: () => Navigator.of(context).pop(false)),
      ),
      body: SafeArea(
        child: wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: ListView(padding: const EdgeInsets.all(24), children: [figure, const SizedBox(height: 28), methods]),
                  ),
                  VerticalDivider(width: 1, color: pos.hairline),
                  SizedBox(width: 400, child: ListView(padding: const EdgeInsets.all(20), children: [entry])),
                ],
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
                children: [figure, const SizedBox(height: 18), methods, const SizedBox(height: 16), entry],
              ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error != null)
                Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_error!, style: TextStyle(color: pos.danger, height: 1.35))),
              SizedBox(
                height: 60,
                child: FilledButton(
                  onPressed: _busy ? null : () => _complete(cart, session),
                  child: _busy
                      ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: pos.accentInk))
                      : Text(tendered + 0.004 < cart.due && (_entered > 0 || _payments.isNotEmpty) ? 'Save part payment' : 'Complete sale',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<double> _quickAmounts(double due) {
    if (due <= 0) return const [];
    final out = <double>[due];
    for (final note in const [5, 10, 20, 50, 100, 200]) {
      final rounded = (due / note).ceil() * note.toDouble();
      if (rounded > due && !out.contains(rounded)) out.add(rounded);
      if (out.length >= 5) break;
    }
    return out;
  }
}

class _MethodPill extends StatelessWidget {
  const _MethodPill({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    return Material(
      color: selected ? pos.accentTint : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(pos.radiusSm),
        side: BorderSide(color: selected ? pos.accent : pos.hairline, width: selected ? 1.5 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(pos.radiusSm),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52, minWidth: 104),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [Text(label, style: TextStyle(fontWeight: selected ? FontWeight.w700 : FontWeight.w500, color: pos.ink))],
            ),
          ),
        ),
      ),
    );
  }
}

class _Numpad extends StatelessWidget {
  const _Numpad({required this.onKey});

  final ValueChanged<String> onKey;

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    const keys = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '.', '0', '⌫'];
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      childAspectRatio: 2.1,
      children: [
        for (final k in keys)
          Material(
            color: pos.ground,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(pos.radiusSm), side: BorderSide(color: pos.hairline)),
            child: InkWell(
              borderRadius: BorderRadius.circular(pos.radiusSm),
              onTap: () => onKey(k),
              child: Center(
                child: k == '⌫'
                    ? Icon(Icons.backspace_outlined, color: pos.ink, semanticLabel: 'Delete')
                    : Text(k, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: pos.ink, fontFeatures: tabular)),
              ),
            ),
          ),
      ],
    );
  }
}

class _SaleDone extends ConsumerStatefulWidget {
  const _SaleDone({required this.result, required this.tendered, required this.due, required this.onDone});

  final SaleResult result;
  final double tendered;
  final double due;
  final VoidCallback onDone;

  @override
  ConsumerState<_SaleDone> createState() => _SaleDoneState();
}

class _SaleDoneState extends ConsumerState<_SaleDone> {
  bool _printing = false;

  Future<void> _print() async {
    setState(() => _printing = true);
    try {
      await ref.read(printerProvider.notifier).printOrder(widget.result.orderId);
      if (mounted) showMessage(context, 'Receipt sent to the printer.');
    } catch (error) {
      if (mounted) showMessage(context, ApiException.from(error).message);
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final money = ref.watch(currencyProvider);
    final change = widget.result.change > 0 ? widget.result.change : (widget.tendered - widget.due).clamp(0, double.infinity).toDouble();
    final partly = widget.result.status == 'partially_paid';

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(partly ? Icons.timelapse : Icons.check_circle_outline, size: 44, color: partly ? pos.muted : pos.positive),
                  const SizedBox(height: 14),
                  Text(partly ? 'Saved as partly paid' : 'Sale complete', textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 4),
                  Text('Order ${widget.result.code}', textAlign: TextAlign.center, style: TextStyle(color: pos.muted)),
                  const SizedBox(height: 28),
                  if (change > 0.004) ...[
                    Text('Change to give', textAlign: TextAlign.center, style: TextStyle(color: pos.muted, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Text(
                      money.format(change),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 48, height: 1, fontWeight: FontWeight.w700, letterSpacing: -1, color: pos.positive, fontFeatures: tabular),
                    ),
                    const SizedBox(height: 28),
                  ],
                  if (widget.result.printError != null) ...[
                    Text('The receipt didn\'t print: ${widget.result.printError}', textAlign: TextAlign.center, style: TextStyle(color: pos.danger, height: 1.35)),
                    const SizedBox(height: 12),
                  ],
                  if (printingSupported)
                    OutlinedButton.icon(
                      onPressed: _printing ? null : _print,
                      icon: const Icon(Icons.print_outlined),
                      label: Text(widget.result.printError == null ? 'Print receipt' : 'Try printing again'),
                    ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 60,
                    child: FilledButton(onPressed: widget.onDone, child: const Text('New sale', style: TextStyle(fontSize: 18))),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The loyalty card question (store Settings → Features → Rewards): 'received',
/// 'given' or 'skipped', or null to go back to the order.
Future<String?> showLoyaltyCardDialog(BuildContext context) {
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Ask about a loyalty card'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Ask the customer for their loyalty card. If they don\'t have one, offer them a new card.'),
          const SizedBox(height: 18),
          FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)), onPressed: () => Navigator.of(context).pop('received'), child: const Text('Loyalty card received')),
          const SizedBox(height: 8),
          FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)), onPressed: () => Navigator.of(context).pop('given'), child: const Text('Loyalty card given')),
          const SizedBox(height: 8),
          OutlinedButton(style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)), onPressed: () => Navigator.of(context).pop('skipped'), child: const Text('Continue anyway')),
        ],
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Back to the order'))],
    ),
  );
}
