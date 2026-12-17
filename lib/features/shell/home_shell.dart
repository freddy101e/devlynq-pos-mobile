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

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () => ref.read(appProvider.notifier).refreshStoreInfo());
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
      groups.putIfAbsent(m.group, () => []).add(m);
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
                  Icon(Icons.settings_outlined, color: pos.muted),
                ],
              ),
            ),
          ),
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
          if (groups.isEmpty)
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
