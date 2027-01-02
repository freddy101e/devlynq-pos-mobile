import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../clock/clock_screen.dart';
import '../dashboard/today_screen.dart';
import '../data/data_list_screen.dart';
import '../orders/orders_screen.dart';
import '../pos/pos_screen.dart';
import '../register/register_screen.dart';
import '../reports/reports_screen.dart';
import '../settings/app_update_install.dart';
import '../settings/settings_screen.dart';

/// The screen for an area of the system.
Widget screenFor(AppModule module) => switch (module.key) {
  'dashboard' => const TodayScreen(),
  'pos' => const PosScreen(),
  'orders' => const OrdersScreen(),
  'register' => const RegisterScreen(),
  'clock' => const ClockScreen(),
  'reports' => const ReportsScreen(),
  _ => DataListScreen(module: module),
};

void openModule(BuildContext context, AppModule module) {
  if (isStoreSetting(module)) {
    openStoreSetting(context, module);
    return;
  }
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => screenFor(module)));
}

/// Tabs on a phone, a rail on a tablet. Only areas the user's role allows appear.
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  int _index = 0;
  late final AppLifecycleListener _lifecycle;

  /// Versions already announced since the app was opened, so the notice shows
  /// once per launch (not on every resume or after signing in again).
  static final _announced = <String>{};

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () => ref.read(appProvider.notifier).refreshStoreInfo());
    // The saved store already knows the last version it offered; the quiet
    // refresh at launch and on resume brings newer ones.
    ref.listenManual<LatestApp?>(
      appProvider.select((app) => app.store?.info.latestApp),
      (_, latest) => _announce(latest),
      fireImmediately: true,
    );
  }

  void _announce(LatestApp? latest) {
    if (latest == null || !latest.newerThan(appVersion) || !_announced.add(latest.version)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) showAppUpdateDialog(context, latest);
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  static const _tabOrder = ['pos', 'dashboard', 'orders', 'clock', 'register'];

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(appProvider.select((s) => s.session))!;
    final tabs = [
      for (final key in _tabOrder)
        if (session.module(key) != null) session.module(key)!,
    ].take(3).toList();
    final pages = [
      for (final m in tabs) screenFor(m),
      MoreScreen(exclude: {for (final t in tabs) t.key}),
    ];
    final labels = [for (final m in tabs) _tabLabel(m), 'More'];
    final icons = [for (final m in tabs) moduleIcon(m.icon), Icons.apps_outlined];
    final index = _index.clamp(0, pages.length - 1);
    final wide = MediaQuery.sizeOf(context).width >= 720;
    final pos = Pos.of(context);

    final body = IndexedStack(index: index, children: pages);

    if (wide) {
      return Scaffold(
        body: Row(
          children: [
            SafeArea(
              child: NavigationRail(
                selectedIndex: index,
                onDestinationSelected: (i) => setState(() => _index = i),
                labelType: NavigationRailLabelType.all,
                groupAlignment: -0.9,
                destinations: [for (var i = 0; i < pages.length; i++) NavigationRailDestination(icon: Icon(icons[i]), label: Text(labels[i]))],
              ),
            ),
            VerticalDivider(width: 1, color: pos.hairline),
            Expanded(child: body),
          ],
        ),
      );
    }

    return Scaffold(
      body: body,
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: pos.hairline)),
        ),
        child: NavigationBar(
          selectedIndex: index,
          onDestinationSelected: (i) => setState(() => _index = i),
          destinations: [for (var i = 0; i < pages.length; i++) NavigationDestination(icon: Icon(icons[i]), label: labels[i])],
        ),
      ),
    );
  }

  String _tabLabel(AppModule m) => switch (m.key) {
    'dashboard' => 'Today',
    'register' => 'Register',
    _ => m.label,
  };
}

/// "Version X is available": Download (Android) or Later. Without Android
/// installs it points to Settings → App updates.
Future<void> showAppUpdateDialog(BuildContext context, LatestApp latest) {
  final size = latest.sizeLabel.isEmpty ? '' : ' (${latest.sizeLabel})';
  return showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      icon: const Icon(Icons.system_update),
      title: const Text('Update available'),
      content: Text(
        'Version ${latest.version}$size of DevLynq POS is ready. You have $appVersion.\n\n'
        '${canInstallAppUpdates ? 'Your store and sign-in stay as they are. ' : ''}'
        'You can also update later from Settings → App updates.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(dialog).pop(), child: const Text('Later')),
        if (canInstallAppUpdates)
          FilledButton.icon(
            onPressed: () {
              Navigator.of(dialog).pop();
              installAppUpdate(context, latest);
            },
            icon: const Icon(Icons.system_update),
            label: Text('Update to ${latest.version}'),
          ),
      ],
    ),
  );
}

/// On More, under the profile card, while the store offers a newer version.
class AppUpdateBanner extends ConsumerWidget {
  const AppUpdateBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final latest = ref.watch(appProvider.select((app) => app.store?.info.latestApp));
    if (latest == null || !latest.newerThan(appVersion)) return const SizedBox.shrink();
    final pos = Pos.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Material(
        color: pos.accent.withValues(alpha: 0.10),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(pos.radius),
          side: BorderSide(color: pos.accent.withValues(alpha: 0.35)),
        ),
        child: ListTile(
          leading: Icon(Icons.system_update, color: pos.accent),
          title: Text('Update available: ${latest.version}', style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text('You have $appVersion. Tap to update.', style: TextStyle(color: pos.muted, fontSize: 13)),
          trailing: Icon(Icons.chevron_right, color: pos.muted),
          onTap: () => showAppUpdateDialog(context, latest),
        ),
      ),
    );
  }
}

/// The areas matching a search: every word must appear in the area's name or
/// group; names that start with the first word come first.
List<AppModule> searchModules(Iterable<AppModule> modules, String query) {
  final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return const [];
  final found = [
    for (final m in modules)
      if (words.every((w) => '${m.label} ${m.group}'.toLowerCase().contains(w))) m,
  ];
  final first = words.first;
  int rank(AppModule m) => m.label.toLowerCase().startsWith(first) ? 0 : (m.label.toLowerCase().contains(first) ? 1 : 2);
  // List.sort isn't stable; keep the menu order between equal ranks.
  final order = {for (var i = 0; i < found.length; i++) found[i]: i};
  found.sort((a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : order[a]! - order[b]!);
  return found;
}

/// Every other area the user may open, grouped like the website's sidebar
/// (Sales, Inventory, Money, People, Settings), with a search at the top.
class MoreScreen extends ConsumerStatefulWidget {
  const MoreScreen({super.key, this.exclude = const {}});

  final Set<String> exclude;

  @override
  ConsumerState<MoreScreen> createState() => _MoreScreenState();
}

class _MoreScreenState extends ConsumerState<MoreScreen> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pos = Pos.of(context);
    final app = ref.watch(appProvider);
    final session = app.session!;
    final store = app.store!;
    final modules = [
      for (final m in session.modules)
        if (!widget.exclude.contains(m.key)) m,
    ];
    final groups = <String, List<AppModule>>{};
    for (final m in modules) {
      if (!isStoreSetting(m)) groups.putIfAbsent(m.group, () => []).add(m);
    }
    final results = searchModules(modules, _query);

    return Scaffold(
      appBar: AppBar(title: const Text('More')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          const SizedBox(height: 12),
          InkWell(
            borderRadius: BorderRadius.circular(pos.radius),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: pos.panel,
                border: Border.all(color: pos.hairline),
                borderRadius: BorderRadius.circular(pos.radius),
              ),
              child: Row(
                children: [
                  StoreMark(name: store.info.name, logo: store.info.logo, size: 44),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(session.displayName, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                        const SizedBox(height: 2),
                        Text(
                          '${store.info.name} · ${session.roles.isEmpty ? session.username : session.roles.join(', ')}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: pos.muted, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    children: [
                      Icon(Icons.settings_outlined, color: pos.accent),
                      Text('Settings', style: TextStyle(color: pos.accent, fontSize: 12)),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const AppUpdateBanner(),
          if (modules.length > 1) ...[
            const SizedBox(height: 14),
            TextField(
              controller: _search,
              onChanged: (value) => setState(() => _query = value),
              textInputAction: TextInputAction.search,
              onSubmitted: (_) {
                if (results.isNotEmpty) openModule(context, results.first);
              },
              decoration: InputDecoration(
                hintText: 'Search',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear',
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(() {
                          _search.clear();
                          _query = '';
                        }),
                      ),
              ),
            ),
          ],
          if (_query.trim().isNotEmpty)
            PanelSection(
              title: results.isEmpty ? 'Nothing matches' : 'Results',
              children: [
                for (final m in results)
                  ListTile(
                    leading: Icon(moduleIcon(m.icon)),
                    title: Text(m.label, style: const TextStyle(fontWeight: FontWeight.w500)),
                    subtitle: Text(m.group, style: TextStyle(color: pos.muted, fontSize: 12)),
                    trailing: Icon(Icons.chevron_right, color: pos.muted),
                    onTap: () => openModule(context, m),
                  ),
              ],
            )
          else
            for (final entry in groups.entries)
              PanelSection(
                title: entry.key,
                children: [
                  for (final m in entry.value)
                    ListTile(
                      leading: Icon(moduleIcon(m.icon)),
                      title: Text(m.label, style: const TextStyle(fontWeight: FontWeight.w500)),
                      trailing: Icon(Icons.chevron_right, color: pos.muted),
                      onTap: () => openModule(context, m),
                    ),
                ],
              ),
          if (modules.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 40),
              child: MessageView(
                icon: Icons.lock_outline,
                title: 'Nothing else to open',
                body: 'Your role only gives access to the tabs below. A manager can give your role more access on the website.',
              ),
            ),
        ],
      ),
    );
  }
}
