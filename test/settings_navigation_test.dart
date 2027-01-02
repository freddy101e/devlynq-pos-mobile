import 'package:devlynq_pos/core/api.dart';
import 'package:devlynq_pos/core/app_state.dart';
import 'package:devlynq_pos/core/models.dart';
import 'package:devlynq_pos/core/theme.dart';
import 'package:devlynq_pos/features/settings/settings_screen.dart';
import 'package:devlynq_pos/features/shell/home_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const taxes = AppModule(key: 'taxes', group: 'Settings', label: 'Taxes', icon: 'taxes', type: 'list', crud: 'ns.taxes');
const taxGroups = AppModule(key: 'tax-groups', group: 'Settings', label: 'Tax groups', icon: 'taxes', type: 'list', crud: 'ns.taxes-groups');
const units = AppModule(key: 'units', group: 'Settings', label: 'Units', icon: 'units', type: 'list', crud: 'ns.units');
const unitGroups = AppModule(key: 'unit-groups', group: 'Settings', label: 'Unit groups', icon: 'units', type: 'list', crud: 'ns.units-groups');

class _SettingsApp extends AppController {
  _SettingsApp(this.modules);

  final List<AppModule> modules;

  @override
  AppState build() => AppState(
    ready: true,
    current: 'https://example.test',
    stores: const [
      LinkedStore(
        address: 'https://example.test',
        info: StoreInfo(url: 'https://example.test', name: 'Test store'),
      ),
    ],
    session: Session(userId: 1, username: 'cashier', displayName: 'Cashier', roles: [], permissions: {}, modules: modules),
  );
}

class _SettingsApi extends Api {
  _SettingsApi() : super('https://example.test');

  @override
  Future<T> get<T>(String path, {Map<String, dynamic>? query}) async {
    if (path.endsWith('/columns')) {
      return <String, dynamic>{
            'name': {'label': 'Name'},
          }
          as T;
    }
    return <String, dynamic>{'data': [], 'current_page': 1, 'last_page': 1} as T;
  }
}

Widget _settingsApp(List<AppModule> modules, Widget home) => ProviderScope(
  overrides: [appProvider.overrideWith(() => _SettingsApp(modules)), apiProvider.overrideWithValue(_SettingsApi())],
  child: MaterialApp(
    theme: buildTheme(palette: StorePalette.defaultLight, brightness: Brightness.light, radius: 12),
    home: home,
  ),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('More consolidates store settings and search opens the matching tab', (tester) async {
    await tester.pumpWidget(_settingsApp([taxes, taxGroups], const MoreScreen()));
    expect(find.text('Tax groups'), findsNothing);

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Taxes'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(Tab, 'Tax groups'), findsOneWidget);
    await tester.tap(find.widgetWithText(Tab, 'Tax groups'));
    await tester.pumpAndSettle();
    expect(find.text('Search tax groups'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'tax groups');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tax groups'));
    await tester.pumpAndSettle();
    expect(find.text('Search tax groups'), findsOneWidget);
  });

  testWidgets('only available setup modules appear and a single group opens directly', (tester) async {
    await tester.pumpWidget(_settingsApp([taxGroups], const SettingsScreen()));
    expect(find.text('Taxes'), findsNothing);
    expect(find.text('Units'), findsNothing);
    await tester.tap(find.text('Tax groups'));
    await tester.pumpAndSettle();
    expect(find.byType(TabBar), findsNothing);
    expect(find.text('Search tax groups'), findsOneWidget);
  });

  testWidgets('unit lists share tabs and updates remain directly accessible', (tester) async {
    await tester.pumpWidget(_settingsApp([units, unitGroups], const SettingsScreen()));
    await tester.tap(find.text('Units'));
    await tester.pumpAndSettle();
    expect(find.text('Search units'), findsOneWidget);
    await tester.tap(find.widgetWithText(Tab, 'Unit groups'));
    await tester.pumpAndSettle();
    expect(find.text('Search unit groups'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('App updates'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(Tab, 'Printer'), findsOneWidget);
    expect(find.widgetWithText(Tab, 'Appearance'), findsOneWidget);
    expect(find.text('Check for updates'), findsOneWidget);
  });
}
