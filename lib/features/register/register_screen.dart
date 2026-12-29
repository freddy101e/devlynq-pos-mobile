import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import 'cash_count.dart';
import 'close_register_screen.dart';

final registersProvider =
    FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
      final session = ref.watch(appProvider.select((s) => s.session))!;
      if (!session.can('devlynq.read.registers')) return const [];
      final list = await ref.watch(apiProvider).get<List>('registers');
      return [for (final r in list) Map<String, dynamic>.from(r as Map)];
    });

/// The cash drawer: open it, add or take out cash, and close it with a count.
class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(appProvider).session?.registersOn == true) {
        ref.read(appProvider.notifier).refreshSession();
      }
    });
  }

  Future<void> _action(
    String action,
    int registerId, {
    required String title,
    required String amountLabel,
    String? note,
    double? suggested,
    bool count = false,
    double? expected,
  }) async {
    final denominations = ref.read(appProvider).session!.cashDenominations;
    // Closing has its own screen: the expected cash, how it adds up, then the count.
    final input = action == 'close'
        ? await Navigator.of(context).push<Map<String, dynamic>>(
            MaterialPageRoute(
              builder: (_) => CloseRegisterScreen(
                registerId: registerId,
                name: title,
                balance: expected ?? 0,
              ),
            ),
          )
        : await showModalBottomSheet<Map<String, dynamic>>(
            context: context,
            isScrollControlled: true,
            builder: (_) => count
                ? CashCountSheet(
                    title: title,
                    note: note,
                    denominations: denominations,
                    expected: expected,
                  )
                : _AmountSheet(
                    title: title,
                    amountLabel: amountLabel,
                    note: note,
                    suggested: suggested,
                  ),
          );
    if (input == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final result = action == 'close'
          ? input
          : await ref
                .read(apiProvider)
                .post<Map>('registers/$action/$registerId', input);
      await ref.read(appProvider.notifier).refreshSession();
      ref.invalidate(registersProvider);
      if (mounted) {
        showMessage(context, switch (action) {
          'open' => 'The register is open.',
          'close' => 'The register is closed.',
          'register-cash-in' => 'Cash added.',
          _ => 'Cash taken out.',
        });
        if (action == 'close' && result['data']?['history'] is Map) {
          final history = result['data']['history'] as Map;
          final expected = toDouble(history['balance_before']);
          final counted = toDouble(history['value']);
          final money = ref.read(currencyProvider);
          await showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Register closed'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ValueRow(
                    label: 'Expected cash',
                    value: money.format(expected),
                  ),
                  ValueRow(label: 'Counted cash', value: money.format(counted)),
                  ValueRow(
                    label: 'Over / short',
                    value: overShortText(counted - expected, money),
                    valueColor: overShortColor(
                      counted - expected,
                      Pos.of(context),
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Done'),
                ),
              ],
            ),
          );
        }
      }
    } catch (error) {
      if (mounted) showMessage(context, ApiException.from(error).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final money = ref.watch(currencyProvider);
    final session = ref.watch(appProvider.select((s) => s.session))!;
    final open = session.register;
    final registers = ref.watch(registersProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Cash register'),
        actions: [
          if (session.can('devlynq.read.registers'))
            IconButton(
              tooltip: 'Daily cash counts',
              icon: const Icon(Icons.event_note_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const DailyCountsScreen()),
              ),
            ),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: () {
              ref.read(appProvider.notifier).refreshSession();
              ref.invalidate(registersProvider);
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
        children: [
          if (open != null) ...[
            Text(
              open['name']?.toString() ?? 'Register',
              style: TextStyle(color: pos.muted, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              money.format(toDouble(open['balance'])),
              style: TextStyle(
                fontSize: 40,
                height: 1,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.8,
                fontFeatures: tabular,
                color: pos.ink,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              session.registerIsShared
                  ? 'In the drawer now. Open for shared sales.'
                  : 'In the drawer now. Open and in use by you.',
              style: TextStyle(color: pos.muted),
            ),
            if (!session.canMoveRegisterCash || !session.canCloseRegister) ...[
              const SizedBox(height: 6),
              Text(switch ((
                session.canMoveRegisterCash,
                session.canCloseRegister,
              )) {
                (false, false) =>
                  'Only authorized staff can move cash or close this register.',
                (false, true) => 'Only authorized staff can move cash.',
                _ => 'Only authorized staff can close this register.',
              }, style: TextStyle(color: pos.muted)),
            ],
            if (session.canMoveRegisterCash) ...[
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _busy
                          ? null
                          : () => _action(
                              'register-cash-in',
                              toInt(open['id'])!,
                              title: 'Add cash',
                              amountLabel: 'Amount added',
                            ),
                      icon: const Icon(Icons.add),
                      label: const Text('Cash in'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _busy
                          ? null
                          : () => _action(
                              'register-cash-out',
                              toInt(open['id'])!,
                              title: 'Take out cash',
                              amountLabel: 'Amount taken out',
                            ),
                      icon: const Icon(Icons.remove),
                      label: const Text('Cash out'),
                    ),
                  ),
                ],
              ),
            ],
            if (session.canCloseRegister) ...[
              const SizedBox(height: 10),
              FilledButton(
                onPressed: _busy
                    ? null
                    : () => _action(
                        'close',
                        toInt(open['id'])!,
                        title: open['name']?.toString() ?? 'register',
                        amountLabel: 'Cash counted in the drawer',
                        count: true,
                        expected: toDouble(open['balance']),
                      ),
                child: const Text('Close the register'),
              ),
            ],
          ] else ...[
            Text(
              'No register open',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 6),
            Text(
              session.registersOn
                  ? 'Open a register before you sell. Count the cash you start with.'
                  : 'This store doesn\'t use cash registers for sales.',
              style: TextStyle(color: pos.muted, height: 1.4),
            ),
          ],
          registers.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(24),
              child: LoadingView(),
            ),
            error: (e, _) => MessageView.error(
              e,
              onRetry: () => ref.invalidate(registersProvider),
            ),
            data: (list) {
              if (list.isEmpty) return const SizedBox.shrink();
              return PanelSection(
                title: 'Registers',
                children: [
                  for (final r in list)
                    ListTile(
                      title: Text(
                        r['name']?.toString() ?? 'Register',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        _statusText(r, session.userId),
                        style: TextStyle(color: pos.muted),
                      ),
                      trailing: open == null && r['status'] == 'closed'
                          ? OutlinedButton(
                              onPressed: _busy
                                  ? null
                                  : () => _action(
                                      'open',
                                      toInt(r['id'])!,
                                      title: 'Open ${r['name']}',
                                      amountLabel:
                                          'Cash in the drawer to start',
                                      note:
                                          'Count each bill and coin you start with.',
                                      count: true,
                                    ),
                              child: const Text('Open'),
                            )
                          : Text(
                              money.format(toDouble(r['balance'])),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontFeatures: tabular,
                              ),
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

  static String _statusText(Map<String, dynamic> r, int me) =>
      switch (r['status']) {
        'opened' when r['shareable'] == true => 'Open · shared',
        'opened' =>
          toInt(r['used_by']) == me
              ? 'Open · you'
              : 'Open · in use by someone else',
        'closed' when r['shareable'] == true => 'Closed · shared',
        'closed' => 'Closed',
        'disabled' => 'Turned off',
        _ => r['status']?.toString() ?? '',
      };
}

class _AmountSheet extends StatefulWidget {
  const _AmountSheet({
    required this.title,
    required this.amountLabel,
    this.note,
    this.suggested,
  });

  final String title;
  final String amountLabel;
  final String? note;
  final double? suggested;

  @override
  State<_AmountSheet> createState() => _AmountSheetState();
}

class _AmountSheetState extends State<_AmountSheet> {
  late final _amount = TextEditingController(
    text: widget.suggested?.toStringAsFixed(2) ?? '',
  );
  final _description = TextEditingController();

  @override
  void dispose() {
    _amount.dispose();
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    return Padding(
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
          Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
          if (widget.note != null) ...[
            const SizedBox(height: 6),
            Text(widget.note!, style: TextStyle(color: pos.muted, height: 1.4)),
          ],
          const SizedBox(height: 16),
          TextField(
            controller: _amount,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: const TextStyle(
              fontFeatures: tabular,
              fontWeight: FontWeight.w600,
              fontSize: 18,
            ),
            decoration: InputDecoration(labelText: widget.amountLabel),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _description,
            decoration: const InputDecoration(labelText: 'Note (optional)'),
          ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: () {
              final value = double.tryParse(_amount.text.replaceAll(',', '.'));
              if (value == null || value < 0) {
                showMessage(context, 'Enter an amount.');
                return;
              }
              Navigator.of(
                context,
              ).pop({'amount': value, 'description': _description.text.trim()});
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}
