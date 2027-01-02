import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../main.dart';
import '../../printing/printer.dart';
import '../../widgets/common.dart';
import '../data/data_list_screen.dart';
import 'app_update_install.dart';
import 'stores_sheet.dart';

final myDevicesProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final list = await ref.watch(apiProvider).get<List>('auth/devices');
  return [for (final d in list) Map<String, dynamic>.from(d as Map)];
});

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(appProvider);
    final storeModules = (app.session?.modules ?? const <AppModule>[]).where(isStoreSetting).toList();
    final latest = app.store?.info.latestApp;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: _SettingsList(
        children: [
          PanelSection(
            title: 'Account',
            children: [
              _SettingsLink(
                icon: Icons.manage_accounts_outlined,
                label: 'Account & store',
                description: 'Profile, linked store and signed-in devices',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const _AccountSettingsScreen())),
              ),
            ],
          ),
          PanelSection(
            title: 'This device',
            children: [
              for (final tab in _DeviceTab.values)
                _SettingsLink(
                  icon: tab.icon,
                  label: tab.label,
                  description: switch (tab) {
                    _DeviceTab.printer => 'Receipt printer, paper width and auto-print',
                    _DeviceTab.appearance => 'Light, dark or system theme',
                    _DeviceTab.updates =>
                      latest != null && latest.newerThan(appVersion) ? 'Version ${latest.version} available' : 'Installed version $appVersion',
                  },
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _DeviceSettingsScreen(initial: tab))),
                ),
            ],
          ),
          if (storeModules.isNotEmpty)
            PanelSection(
              title: 'Store setup',
              children: [
                for (final module in storeModules.where((m) => _CatalogGroup.forKey(m.key) == null))
                  _SettingsLink(icon: moduleIcon(module.icon), label: module.label, onTap: () => openStoreSetting(context, module)),
                for (final group in _CatalogGroup.values)
                  if (group.available(storeModules) case final tabs when tabs.isNotEmpty)
                    _SettingsLink(
                      icon: moduleIcon(tabs.first.icon),
                      label: tabs.length == 1 ? tabs.first.label : group.label,
                      description: tabs.length > 1 ? tabs.map((tab) => tab.label).join(' · ') : null,
                      onTap: () => openStoreSetting(context, tabs.first),
                    ),
              ],
            ),
        ],
      ),
    );
  }
}

bool isStoreSetting(AppModule module) => module.group == 'Settings' || module.key == 'payment-types' || _CatalogGroup.forKey(module.key) != null;

void openStoreSetting(BuildContext context, AppModule module) {
  final group = _CatalogGroup.forKey(module.key);
  Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => group == null ? DataListScreen(module: module) : _CatalogSettingsScreen(group: group, initialKey: module.key),
    ),
  );
}

enum _CatalogGroup {
  taxes('Taxes', ['taxes', 'tax-groups']),
  units('Units', ['units', 'unit-groups']);

  const _CatalogGroup(this.label, this.keys);

  final String label;
  final List<String> keys;

  static _CatalogGroup? forKey(String key) {
    for (final group in values) {
      if (group.keys.contains(key)) return group;
    }
    return null;
  }

  List<AppModule> available(Iterable<AppModule> modules) {
    final byKey = {for (final module in modules) module.key: module};
    return [
      for (final key in keys)
        if (byKey[key] case final AppModule module) module,
    ];
  }
}

class _CatalogSettingsScreen extends ConsumerWidget {
  const _CatalogSettingsScreen({required this.group, required this.initialKey});

  final _CatalogGroup group;
  final String initialKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final modules = group.available(ref.watch(appProvider.select((app) => app.session?.modules)) ?? const []);
    if (modules.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(group.label)),
        body: const MessageView(icon: Icons.lock_outline, title: 'You do not have access to these settings.'),
      );
    }
    if (modules.length == 1) return DataListScreen(key: ValueKey(modules.single.key), module: modules.single);

    return _SettingsTabs(
      key: ValueKey(modules.map((module) => module.key).join('/')),
      title: group.label,
      initialIndex: modules.indexWhere((module) => module.key == initialKey).clamp(0, modules.length - 1),
      labels: [for (final module in modules) module.label],
      pages: [for (final module in modules) DataListScreen(key: ValueKey(module.key), module: module, showAppBar: false)],
    );
  }
}

enum _DeviceTab {
  printer('Printer', Icons.print_outlined),
  appearance('Appearance', Icons.palette_outlined),
  updates('App updates', Icons.system_update_outlined);

  const _DeviceTab(this.label, this.icon);

  final String label;
  final IconData icon;
}

class _DeviceSettingsScreen extends StatelessWidget {
  const _DeviceSettingsScreen({required this.initial});

  final _DeviceTab initial;

  @override
  Widget build(BuildContext context) => _SettingsTabs(
    title: 'This device',
    initialIndex: initial.index,
    labels: [for (final tab in _DeviceTab.values) tab.label],
    pages: const [
      _SettingsList(key: PageStorageKey('printer-settings'), children: [_PrinterSettings()]),
      _SettingsList(key: PageStorageKey('appearance-settings'), children: [_AppearanceSettings()]),
      _SettingsList(key: PageStorageKey('update-settings'), children: [AppUpdatesSection()]),
    ],
  );
}

class _SettingsTabs extends StatelessWidget {
  const _SettingsTabs({super.key, required this.title, required this.initialIndex, required this.labels, required this.pages});

  final String title;
  final int initialIndex;
  final List<String> labels;
  final List<Widget> pages;

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    return DefaultTabController(
      length: labels.length,
      initialIndex: initialIndex,
      child: Scaffold(
        appBar: AppBar(
          title: Text(title),
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelColor: pos.accent,
            unselectedLabelColor: pos.muted,
            indicatorColor: pos.accent,
            dividerColor: pos.hairline,
            tabs: [for (final label in labels) Tab(text: label)],
          ),
        ),
        body: TabBarView(children: pages),
      ),
    );
  }
}

class _SettingsList extends StatelessWidget {
  const _SettingsList({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: children);
}

class _SettingsLink extends StatelessWidget {
  const _SettingsLink({required this.icon, required this.label, required this.onTap, this.description});

  final IconData icon;
  final String label;
  final String? description;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon),
    title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
    subtitle: description == null ? null : Text(description!),
    trailing: Icon(Icons.chevron_right, color: Pos.of(context).muted),
    onTap: onTap,
  );
}

class _AccountSettingsScreen extends ConsumerWidget {
  const _AccountSettingsScreen();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pos = Pos.of(context);
    final app = ref.watch(appProvider);
    final session = app.session!;
    final store = app.store!;
    final devices = ref.watch(myDevicesProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Account & store')),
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
            title: 'Your signed-in devices',
            children: devices.when(
              loading: () => [const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator(minHeight: 2))],
              error: (e, _) => [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(ApiException.from(e).message, style: TextStyle(color: pos.danger)),
                ),
              ],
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
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(true),
                      child: Text('Remove', style: TextStyle(color: Pos.of(context).danger)),
                    ),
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
          Text(
            'DevLynq POS $appVersion',
            textAlign: TextAlign.center,
            style: TextStyle(color: pos.muted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _PrinterSettings extends ConsumerWidget {
  const _PrinterSettings();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pos = Pos.of(context);
    final printer = ref.watch(printerProvider);
    return PanelSection(
      title: 'Printer',
      children: printingSupported
          ? [
              ListTile(
                leading: const Icon(Icons.print_outlined),
                title: Text(printer.ready ? (printer.name?.isNotEmpty ?? false ? printer.name! : printer.address!) : 'No printer chosen'),
                subtitle: Text(
                  printer.ready
                      ? '${switch (printer.connection) {
                          PrinterConnection.usb => 'USB',
                          PrinterConnection.network => 'Network · ${printer.address}',
                          _ => 'Bluetooth',
                        }} · ${printer.paper} mm paper'
                      : 'Choose a Bluetooth, USB or network receipt printer.',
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
                    Expanded(
                      child: Text(
                        'Paper width',
                        style: TextStyle(color: pos.ink, fontWeight: FontWeight.w500),
                      ),
                    ),
                    SegmentedButton<int>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: 58, label: Text('58 mm')),
                        ButtonSegment(value: 80, label: Text('80 mm')),
                      ],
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
    );
  }
}

class _AppearanceSettings extends ConsumerWidget {
  const _AppearanceSettings();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(appearanceProvider);
    return PanelSection(
      children: [
        RadioGroup<String>(
          groupValue: appearance,
          onChanged: (v) => ref.read(appearanceProvider.notifier).set(v!),
          child: Column(
            children: [for (final entry in AppearanceController.choices.entries) RadioListTile<String>(value: entry.key, title: Text(entry.value))],
          ),
        ),
      ],
    );
  }
}

class _PrinterPicker extends ConsumerStatefulWidget {
  const _PrinterPicker();

  @override
  ConsumerState<_PrinterPicker> createState() => _PrinterPickerState();
}

class _PrinterPickerState extends ConsumerState<_PrinterPicker> {
  late PrinterConnection _connection = nativePrintingSupported ? ref.read(printerProvider).connection : PrinterConnection.network;
  List<PrinterDevice>? _devices;
  String? _error;
  late final _ip = TextEditingController();
  late final _port = TextEditingController(text: '$networkPrinterPort');
  bool _testing = false;

  @override
  void initState() {
    super.initState();
    final current = ref.read(printerProvider);
    if (current.connection == PrinterConnection.network && current.ready) {
      final (host, port) = parseNetworkAddress(current.address!);
      _ip.text = host;
      _port.text = '$port';
    }
    _scan();
  }

  @override
  void dispose() {
    _ip.dispose();
    _port.dispose();
    super.dispose();
  }

  /// Saves the network printer; with [test], also prints a test receipt.
  Future<void> _saveNetwork({bool test = false}) async {
    final host = _ip.text.trim();
    final port = int.tryParse(_port.text.trim()) ?? 0;
    if (!RegExp(r'^[A-Za-z0-9.\-]+$').hasMatch(host) || port < 1 || port > 65535) {
      setState(() => _error = 'Enter the printer\'s IP address (for example 192.168.18.200) and port (usually 9100).');
      return;
    }
    final current = ref.read(printerProvider);
    await ref.read(printerProvider.notifier).update(current.copyWith(connection: PrinterConnection.network, address: '$host:$port', name: 'Network printer $host'));
    if (!test) {
      if (mounted) Navigator.of(context).pop();
      return;
    }
    setState(() {
      _testing = true;
      _error = null;
    });
    try {
      await ref.read(printerProvider.notifier).printTest();
      if (mounted) {
        Navigator.of(context).pop();
        showMessage(context, 'Test receipt sent to $host.');
      }
    } catch (error) {
      if (mounted) setState(() => _error = ApiException.from(error).message);
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _scan() async {
    setState(() {
      _devices = null;
      _error = null;
    });
    if (_connection == PrinterConnection.network) {
      setState(() => _devices = const []);
      return;
    }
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
    final network = _connection == PrinterConnection.network;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Choose a printer', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            SegmentedButton<PrinterConnection>(
              showSelectedIcon: false,
              segments: [
                if (nativePrintingSupported) ...const [
                  ButtonSegment(value: PrinterConnection.bluetooth, label: Text('Bluetooth'), icon: Icon(Icons.bluetooth)),
                  ButtonSegment(value: PrinterConnection.usb, label: Text('USB'), icon: Icon(Icons.usb)),
                ],
                const ButtonSegment(value: PrinterConnection.network, label: Text('Network'), icon: Icon(Icons.lan_outlined)),
              ],
              selected: {_connection},
              onSelectionChanged: (v) {
                _connection = v.first;
                _scan();
              },
            ),
            const SizedBox(height: 12),
            if (network) ...[
              Text(
                'For a printer plugged into your network, like a Rongta or Epson with an Ethernet port. Its IP is on the self-test page (hold the feed button while turning it on). This device must be on the same network.',
                style: TextStyle(color: pos.muted, height: 1.4),
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _ip,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      autocorrect: false,
                      decoration: const InputDecoration(labelText: 'Printer IP address', hintText: '192.168.18.200'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _port,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Port'),
                    ),
                  ),
                ],
              ),
              if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: TextStyle(color: pos.danger, height: 1.35))),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: _testing ? null : () => _saveNetwork(test: true),
                icon: _testing
                    ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: pos.accentInk))
                    : const Icon(Icons.receipt_long_outlined),
                label: const Text('Save and print a test'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(onPressed: _testing ? null : () => _saveNetwork(), child: const Text('Save')),
            ],
            if (!network && _error != null) Padding(padding: const EdgeInsets.all(8), child: Text(_error!, style: TextStyle(color: pos.danger))),
            if (!network && _devices == null && _error == null) const Padding(padding: EdgeInsets.all(20), child: LoadingView()),
            if (!network && _devices != null && _devices!.isEmpty)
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
            if (!network) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(onPressed: _scan, icon: const Icon(Icons.refresh), label: const Text('Look again')),
            ],
          ],
        ),
      ),
    );
  }
}

/// The app installs updates itself only on Android.
bool get canInstallAppUpdates => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// Opens the store's APK in the browser, which downloads it to install. The
/// fallback when the in-app download fails (`installAppUpdate`).
Future<void> downloadAppUpdate(BuildContext context, LatestApp latest) async {
  final opened = await launchUrl(Uri.parse(latest.downloadUrl), mode: LaunchMode.externalApplication);
  if (!opened && context.mounted) showMessage(context, 'Could not open the download. Open ${latest.downloadUrl} in your browser.');
}

/// Settings → App updates: the installed version, the newest one the store
/// offers, and a button that downloads it in the browser to install.
class AppUpdatesSection extends ConsumerStatefulWidget {
  const AppUpdatesSection({super.key});

  @override
  ConsumerState<AppUpdatesSection> createState() => _AppUpdatesSectionState();
}

class _AppUpdatesSectionState extends ConsumerState<AppUpdatesSection> {
  bool _checking = false;
  String? _error;
  bool _checked = false;

  Future<void> _check() async {
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      await ref.read(appProvider.notifier).checkForUpdate();
      if (mounted) setState(() => _checked = true);
    } catch (error) {
      if (mounted) setState(() => _error = ApiException.from(error).message);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final latest = ref.watch(appProvider.select((app) => app.store?.info.latestApp));
    final update = latest != null && latest.newerThan(appVersion);
    final canInstall = canInstallAppUpdates;

    final String status;
    if (latest == null) {
      status = 'The store does not offer an app version yet.';
    } else if (update) {
      status = 'Version ${latest.version} is available${latest.sizeLabel.isEmpty ? '' : ' (${latest.sizeLabel})'}.';
    } else {
      status = _checked ? 'You have the latest version.' : 'You have the latest version the store offers.';
    }

    return PanelSection(
      title: 'App updates',
      children: [
        ListTile(
          leading: Icon(update ? Icons.system_update : Icons.verified_outlined, color: update ? pos.accent : pos.muted),
          title: Text('Installed: version $appVersion', style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(status, style: TextStyle(color: update ? pos.ink : pos.muted)),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(_error!, style: TextStyle(color: pos.danger)),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (update && canInstall)
                FilledButton.icon(
                  onPressed: () => installAppUpdate(context, latest),
                  icon: const Icon(Icons.system_update),
                  label: Text('Update to ${latest.version}'),
                ),
              OutlinedButton.icon(
                onPressed: _checking ? null : _check,
                icon: _checking
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.refresh),
                label: Text(_checking ? 'Checking…' : 'Check for updates'),
              ),
            ],
          ),
        ),
        if (update && canInstall)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: Text(
              'The app downloads the update, then Android asks you to tap Update. '
              'The first time, Android also asks to allow installs from DevLynq POS. Your store and sign-in stay as they are.',
              style: TextStyle(color: pos.muted, fontSize: 13),
            ),
          ),
      ],
    );
  }
}
