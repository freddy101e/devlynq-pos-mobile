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
  @override
  Future<T> post<T>(String path, [Object? data]) async {
    calls.add(path);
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
    await tester.enterText(find.byType(TextField).first, '58');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(api.calls, ['registers/close/1']);
    expect(find.text('Expected cash'), findsOneWidget);
    expect(find.text('Counted cash'), findsOneWidget);
    expect(find.text('Over / short'), findsOneWidget);
    expect(find.text(r'$58.00'), findsOneWidget);
    expect(find.textContaining('-'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}

