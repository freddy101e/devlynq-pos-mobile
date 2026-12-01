import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../main.dart';
import '../../printing/printer.dart';
import '../../widgets/common.dart';
import 'stores_sheet.dart';

final myDevicesProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final list = await ref.watch(apiProvider).get<List>('auth/devices');
  return [for (final d in list) Map<String, dynamic>.from(d as Map)];
});

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pos = Pos.of(context);
    final app = ref.watch(appProvider);
    final session = app.session!;
    final store = app.store!;
    final appearance = ref.watch(appearanceProvider);
    final printer = ref.watch(printerProvider);
    final devices = ref.watch(myDevicesProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
        children: [
          PanelSection(
            title: 'You',
            children: [
              ValueRow(label: 'Name', value: session.displayName),
              ValueRow(label: 'Username', value: session.username),
              if (session.roles.isNotEmpty) ValueRow(label: 'Role', value: session.roles.join(', ')),
            ],
          ),
          PanelSection(
            title: 'Store',
            children: [
              ListTile(
                leading: StoreMark(name: store.info.name, logo: store.info.logo, size: 40),
                title: Text(store.info.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(store.address.replaceFirst(RegExp(r'^https?://'), ''), style: TextStyle(color: pos.muted)),
              ),
              ListTile(
                leading: const Icon(Icons.swap_horiz),
                title: Text(app.stores.length > 1 ? 'Switch or link a store' : 'Link another store'),
                trailing: Icon(Icons.chevron_right, color: pos.muted),
                onTap: () => showStoresSheet(context),
              ),
            ],
          ),
          PanelSection(
            title: 'Printer',
            children: printingSupported
                ? [
                    ListTile(
                      leading: const Icon(Icons.print_outlined),
                      title: Text(printer.ready ? (printer.name?.isNotEmpty ?? false ? printer.name! : printer.address!) : 'No printer chosen'),
                      subtitle: Text(
                        printer.ready ? '${printer.connection == PrinterConnection.usb ? 'USB' : 'Bluetooth'} · ${printer.paper} mm paper' : 'Pair the printer in Android settings first, then choose it here.',
                        style: TextStyle(color: pos.muted),
                      ),
                      trailing: Icon(Icons.chevron_right, color: pos.muted),
                      onTap: () => showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (_) => const _PrinterPicker()),
                    ),
                    SwitchListTile(
                      title: const Text('Print after every sale'),
                      value: printer.autoPrint,
                      onChanged: (v) => ref.read(printerProvider.notifier).update(printer.copyWith(autoPrint: v)),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      child: Row(
                        children: [
                          Expanded(child: Text('Paper width', style: TextStyle(color: pos.ink, fontWeight: FontWeight.w500))),
                          SegmentedButton<int>(
                            showSelectedIcon: false,
                            segments: const [ButtonSegment(value: 58, label: Text('58 mm')), ButtonSegment(value: 80, label: Text('80 mm'))],
                            selected: {printer.paper},
                            onSelectionChanged: (v) => ref.read(printerProvider.notifier).update(printer.copyWith(paper: v.first)),
                          ),
                        ],
                      ),
                    ),
                    ListTile(
                      leading: const Icon(Icons.receipt_outlined),
                      title: const Text('Print a test receipt'),
                      enabled: printer.ready,
                      onTap: () async {
                        try {
                          await ref.read(printerProvider.notifier).printTest();
                          if (context.mounted) showMessage(context, 'Test receipt sent.');
                        } catch (error) {
                          if (context.mounted) showMessage(context, ApiException.from(error).message);
                        }
                      },
                    ),
                  ]
                : [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text('Receipt printing over Bluetooth or USB works in the Android app.', style: TextStyle(color: pos.muted)),
                    ),
                  ],
          ),
          PanelSection(
            title: 'Look',
            children: [
              RadioGroup<String>(
                groupValue: appearance,
                onChanged: (v) => ref.read(appearanceProvider.notifier).set(v!),
                child: Column(
                  children: [
                    for (final entry in AppearanceController.choices.entries) RadioListTile<String>(value: entry.key, title: Text(entry.value)),
                  ],
                ),
              ),
            ],
          ),
          PanelSection(
            title: 'Your signed-in devices',
            children: devices.when(
              loading: () => [const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator(minHeight: 2))],
              error: (e, _) => [Padding(padding: const EdgeInsets.all(16), child: Text(ApiException.from(e).message, style: TextStyle(color: pos.danger)))],
              data: (list) => [
                for (final d in list)
                  ListTile(
                    leading: Icon(d['current'] == true ? Icons.phone_android : Icons.devices_other_outlined),
                    title: Text(d['device']?.toString() ?? 'Device'),
                    subtitle: Text(
                      d['current'] == true ? 'This device' : 'Last used ${shortDate(d['last_used_at']?.toString())}',
                      style: TextStyle(color: pos.muted),
                    ),
                    trailing: d['current'] == true
                        ? null
                        : TextButton(
                            onPressed: () async {
                              try {
                                await ref.read(apiProvider).delete('auth/devices/${d['id']}');
                                ref.invalidate(myDevicesProvider);
                              } catch (error) {
                                if (context.mounted) showMessage(context, ApiException.from(error).message);
                              }
                            },
                            child: Text('Sign out', style: TextStyle(color: pos.danger)),
                          ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            onPressed: () async {
              Navigator.of(context).popUntil((r) => r.isFirst);
              await ref.read(appProvider.notifier).signOut();
            },
            icon: const Icon(Icons.logout),
            label: const Text('Sign out'),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: Text('Remove ${store.info.name} from this device?'),
                  content: const Text('You are signed out and the store is removed from this device. Link it again any time.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Keep it')),
                    TextButton(onPressed: () => Navigator.of(context).pop(true), child: Text('Remove', style: TextStyle(color: Pos.of(context).danger))),
                  ],
                ),
              );
              if (ok == true && context.mounted) {
                Navigator.of(context).popUntil((r) => r.isFirst);
                await ref.read(appProvider.notifier).unlink(store.address);
              }
            },
            child: Text('Remove this store from the device', style: TextStyle(color: pos.danger)),
          ),
          const SizedBox(height: 16),
          Text('DevLynq POS $appVersion', textAlign: TextAlign.center, style: TextStyle(color: pos.muted, fontSize: 12)),
        ],
      ),
    );
  }
}

class _PrinterPicker extends ConsumerStatefulWidget {
  const _PrinterPicker();

  @override
  ConsumerState<_PrinterPicker> createState() => _PrinterPickerState();
}

class _PrinterPickerState extends ConsumerState<_PrinterPicker> {
  late PrinterConnection _connection = ref.read(printerProvider).connection;
  List<PrinterDevice>? _devices;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scan();
  }

  Future<void> _scan() async {
    setState(() {
      _devices = null;
      _error = null;
    });
    try {
      final list = await ref.read(printerProvider.notifier).devices(_connection);
      if (mounted) setState(() => _devices = list);
    } catch (error) {
      if (mounted) setState(() => _error = ApiException.from(error).message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final current = ref.watch(printerProvider);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Choose a printer', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            SegmentedButton<PrinterConnection>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: PrinterConnection.bluetooth, label: Text('Bluetooth'), icon: Icon(Icons.bluetooth)),
                ButtonSegment(value: PrinterConnection.usb, label: Text('USB'), icon: Icon(Icons.usb)),
              ],
              selected: {_connection},
              onSelectionChanged: (v) {
                _connection = v.first;
                _scan();
              },
            ),
            const SizedBox(height: 12),
            if (_error != null) Padding(padding: const EdgeInsets.all(8), child: Text(_error!, style: TextStyle(color: pos.danger))),
            if (_devices == null && _error == null) const Padding(padding: EdgeInsets.all(20), child: LoadingView()),
            if (_devices != null && _devices!.isEmpty)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  _connection == PrinterConnection.bluetooth
                      ? 'No paired printers. Pair the printer in Android Settings → Bluetooth, then come back.'
                      : 'No USB printer found. Connect it with a data cable (and an OTG adapter if needed), turn it on and try again.',
                  style: TextStyle(color: pos.muted, height: 1.4),
                ),
              ),
            for (final d in _devices ?? const <PrinterDevice>[])
              ListTile(
                leading: Icon(_connection == PrinterConnection.usb ? Icons.usb : Icons.print_outlined),
                title: Text(d.name),
                subtitle: Text(d.note ?? d.address, style: TextStyle(color: pos.muted)),
                trailing: current.address == d.address ? Icon(Icons.check_circle, color: pos.accent) : null,
                onTap: () {
                  ref.read(printerProvider.notifier).update(current.copyWith(connection: _connection, address: d.address, name: d.name));
                  Navigator.of(context).pop();
                },
              ),
            const SizedBox(height: 8),
            OutlinedButton.icon(onPressed: _scan, icon: const Icon(Icons.refresh), label: const Text('Look again')),
          ],
        ),
      ),
    );
  }
}
