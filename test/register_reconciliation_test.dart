import 'package:devlynq_pos/core/api.dart';
import 'package:devlynq_pos/core/app_state.dart';
import 'package:devlynq_pos/core/models.dart';
import 'package:devlynq_pos/core/theme.dart';
import 'package:devlynq_pos/features/register/register_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class RegisterApp extends AppController {
  @override
  AppState build() => const AppState(
    ready: true,
    session: Session(
      userId: 1,
      username: 'cashier',
      displayName: 'Cashier',
      roles: [],
      permissions: {'devlynq.use.registers'},
      modules: [],
      registersOn: true,
      register: {'id': 1, 'name': 'Till 1', 'balance': 60},
    ),
  );
  @override
  Future<void> refreshSession() async {}
}

class RegisterApi extends Api {
  RegisterApi() : super('https://example.test');
  final calls = <String>[];
  final bodies = <Object?>[];
  @override
  Future<T> post<T>(String path, [Object? data]) async {
    calls.add(path);
    bodies.add(data);
    return {
          'data': {
            'history': {'balance_before': 60, 'value': 58},
          },
        }
        as T;
  }
}

void main() {
  testWidgets('closing a register displays expected, counted and shortage', (
    tester,
  ) async {
    final api = RegisterApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiProvider.overrideWithValue(api),
          appProvider.overrideWith(RegisterApp.new),
        ],
        child: MaterialApp(
          theme: buildTheme(
            palette: StorePalette.defaultLight,
            brightness: Brightness.light,
            radius: 12,
          ),
          home: const RegisterScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close the register'));
    await tester.pumpAndSettle();
    // Count $58 by bills and coins: 1 ├ù $50, 1 ├ù $5, 1 ├ù $2, 1 ├ù $1.
    for (final value in ['50.0', '5.0', '2.0', '1.0']) {
      final field = find.byKey(ValueKey('count-$value'));
      await tester.ensureVisible(field);
      await tester.enterText(field, '1');
    }
    await tester.pump();
    expect(find.text(r'$2.00 short'), findsOneWidget);
    final save = find.text(r'Save $58.00');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(api.calls, ['registers/close/1']);
    final body = api.bodies.single as Map;
    expect(body['amount'], 58);
    expect(body['counts'], [
      {'value': 50.0, 'quantity': 1},
      {'value': 5.0, 'quantity': 1},
      {'value': 2.0, 'quantity': 1},
      {'value': 1.0, 'quantity': 1},
    ]);
    expect(find.text('Expected cash'), findsOneWidget);
    expect(find.text('Counted cash'), findsOneWidget);
    expect(find.text('Over / short'), findsOneWidget);
    expect(find.text(r'$58.00'), findsOneWidget);
    expect(find.text(r'$2.00 short'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

