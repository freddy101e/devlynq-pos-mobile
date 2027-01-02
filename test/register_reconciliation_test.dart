import 'package:devlynq_pos/core/api.dart';
import 'package:devlynq_pos/core/app_state.dart';
import 'package:devlynq_pos/core/models.dart';
import 'package:devlynq_pos/core/theme.dart';
import 'package:devlynq_pos/features/register/close_register_screen.dart';
import 'package:devlynq_pos/features/register/register_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class RegisterApp extends AppController {
  RegisterApp({this.register = const {'id': 1, 'name': 'Till 1', 'balance': 60}});

  final Map<String, dynamic> register;

  @override
  AppState build() => AppState(
    ready: true,
    session: Session(
      userId: 1,
      username: 'cashier',
      displayName: 'Cashier',
      roles: [],
      permissions: {'devlynq.use.registers'},
      modules: [],
      registersOn: true,
      register: register,
    ),
  );
  @override
  Future<void> refreshSession() async {}
}

class RegisterApi extends Api {
  RegisterApi() : super('https://example.test');
  final calls = <String>[];
  final bodies = <Object?>[];

  /// Opening $50 + cash sales $25 − change $5 + cash in $10 − cash out $20 = $60; $30 on card.
  static const summary = {
    'register': {'id': 1, 'name': 'Till 1'},
    'opening_id': 12,
    'float_suggestion_available': true,
    'opened_at': '2026-12-12T09:00:00-06:00',
    'opened_by': 'cashier',
    'opening_counts': null,
    'cash': {'opening': 50, 'sales': 25, 'change': 5, 'sales_after_change': 20, 'refunds': 0, 'cash_in': 10, 'cash_out': 20, 'expected': 60, 'other': 0},
    'payments': [
      {'label': 'Cash', 'identifier': 'cash-payment', 'is_cash': true, 'count': 1, 'net': 20, 'entries': []},
      {
        'label': 'Bank Transfer',
        'identifier': 'bank-payment',
        'is_cash': false,
        'count': 1,
        'net': 30,
        'entries': [
          {'type': 'payment', 'value': 30, 'order': '261212-002', 'at': '2026-12-12T10:00:00-06:00', 'by': 'cashier'},
        ],
      },
    ],
    'not_in_drawer': 30,
    'sales_total': 50,
    'orders': 2,
    'cash_ins': [
      {'type': 'cash_in', 'value': 10, 'description': 'Float top-up', 'at': '2026-12-12T09:30:00-06:00', 'by': 'cashier'},
    ],
    'cash_outs': [
      {'type': 'cash_out', 'value': 20, 'description': 'Ice and cups', 'at': '2026-12-12T11:00:00-06:00', 'by': 'cashier'},
    ],
    'cash_sales': [
      {'type': 'payment', 'value': 25, 'order': '261212-001', 'at': '2026-12-12T09:45:00-06:00', 'by': 'cashier'},
      {'type': 'change', 'value': 5, 'order': '261212-001', 'at': '2026-12-12T09:45:00-06:00', 'by': 'cashier'},
    ],
  };

  @override
  Future<T> get<T>(String path, {Map<String, dynamic>? query}) async {
    calls.add(path);
    return summary as T;
  }

  @override
  Future<T> post<T>(String path, [Object? data]) async {
    calls.add(path);
    bodies.add(data);
    if (path.endsWith('/float-suggestion')) {
      return {
        'suggestion': {
          'remove': 50, 'remaining': 50, 'small_change': 0, 'small_change_target': 20,
          'rows': [{'value': 50, 'remove': 1, 'keep': 1}],
        },
      } as T;
    }
    return {
          'data': {
            'history': {'balance_before': 60, 'value': 58},
          },
        }
        as T;
  }
}

void main() {
  testWidgets('the closing screen suggests cash to remove without changing the full count', (tester) async {
    final api = RegisterApi();
    await tester.pumpWidget(ProviderScope(
      overrides: [apiProvider.overrideWithValue(api), appProvider.overrideWith(RegisterApp.new)],
      child: MaterialApp(
        theme: buildTheme(palette: StorePalette.defaultLight, brightness: Brightness.light, radius: 12),
        home: const CloseRegisterScreen(registerId: 1, name: 'Till 1', balance: 60),
      ),
    ));
    await tester.pumpAndSettle();
    final list = find.descendant(of: find.byType(CloseRegisterScreen), matching: find.byType(Scrollable)).first;
    final fifties = find.byKey(const ValueKey('count-50.0'));
    await tester.scrollUntilVisible(fifties, 200, scrollable: list);
    await tester.enterText(fifties, '2');
    await tester.pump();
    expect(api.calls, ['registers/1/closing-summary']);

    final suggestion = find.text('Cash to take out');
    await tester.scrollUntilVisible(suggestion, 160, scrollable: list);
    await tester.tap(suggestion);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(api.calls.last, 'registers/1/float-suggestion');
    expect(api.bodies.single, {'opening_id': 12, 'counts': [{'value': 50.0, 'quantity': 2}]});
    expect(find.text('Leave in'), findsOneWidget);
    expect(find.text(r'Counted $100.00'), findsOneWidget);
    expect(find.text(r'$40.00 over'), findsOneWidget);
  });

  for (final canClose in [false, true]) {
    testWidgets('shared till uses server permissions (can close: $canClose)', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appProvider.overrideWith(() => RegisterApp(register: {
              'id': 1,
              'name': 'Main',
              'balance': 60,
              'shareable': true,
              'used_by': 2,
              'can_close': canClose,
              'can_move_cash': false,
            })),
          ],
          child: MaterialApp(
            theme: buildTheme(palette: StorePalette.defaultLight, brightness: Brightness.light, radius: 12),
            home: const RegisterScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('In the drawer now. Open for shared sales.'), findsOneWidget);
      expect(find.text('Cash in'), findsNothing);
      expect(find.text('Cash out'), findsNothing);
      expect(find.text('Close the register'), canClose ? findsOneWidget : findsNothing);
    });
  }

  testWidgets('closing a register shows how the drawer adds up, then counts it', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    final api = RegisterApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(api), appProvider.overrideWith(RegisterApp.new)],
        child: MaterialApp(
          theme: buildTheme(palette: StorePalette.defaultLight, brightness: Brightness.light, radius: 12),
          home: const RegisterScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close the register'));
    await tester.pumpAndSettle();

    // The breakdown, totals first.
    expect(api.calls, ['registers/1/closing-summary']);
    expect(find.text('Close Till 1'), findsOneWidget);
    expect(find.text('Cash that should be in the drawer'), findsOneWidget);
    expect(find.text('Cash sales after change'), findsOneWidget);
    expect(find.text(r'+ $20.00'), findsOneWidget);
    expect(find.text(r'+ $25.00'), findsNothing);
    await tester.tap(find.text('Cash sales after change'));
    await tester.pumpAndSettle();
    expect(find.text(r'− $5.00'), findsOneWidget);
    await tester.tap(find.text('Cash sales after change'));
    await tester.pumpAndSettle();
    expect(find.text(r'+ $10.00'), findsOneWidget);
    expect(find.text(r'− $20.00'), findsOneWidget);
    expect(find.text('Expected in the drawer'), findsOneWidget);
    expect(find.text('Ice and cups'), findsNothing);

    // Cash out opens to show what was taken out.
    await tester.tap(find.text('Cash out'));
    await tester.pumpAndSettle();
    expect(find.text('Ice and cups'), findsOneWidget);

    // Card and transfer are listed apart.
    final list = find.descendant(of: find.byType(CloseRegisterScreen), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.text('Bank Transfer'), 200, scrollable: list);
    expect(find.text('Not in the drawer'), findsOneWidget);

    // Count $58 by bills and coins: 1 × $50, 1 × $5, 1 × $2, 1 × $1.
    for (final value in ['50.0', '5.0', '2.0', '1.0']) {
      final field = find.byKey(ValueKey('count-$value'));
      await tester.scrollUntilVisible(field, 200, scrollable: list);
      await tester.enterText(field, '1');
    }
    await tester.pump();
    expect(find.text(r'Counted $58.00'), findsOneWidget);
    expect(find.text(r'$2.00 short'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('close-register')));
    await tester.pumpAndSettle();

    final confirmation = find.byType(AlertDialog);
    expect(find.text('Close Till 1?'), findsOneWidget);
    expect(find.descendant(of: confirmation, matching: find.text(r'$58.00')), findsOneWidget);
    expect(api.bodies, isEmpty);
    await tester.tap(find.text('Keep counting'));
    await tester.pumpAndSettle();
    expect(api.bodies, isEmpty);
    expect(find.text(r'Counted $58.00'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('close-register')));
    await tester.pumpAndSettle();
    final approve = find.widgetWithText(FilledButton, 'Approve and close');
    expect(tester.widget<FilledButton>(approve).onPressed, isNull);
    await tester.enterText(find.widgetWithText(TextField, 'Explain the cash difference'), 'Recount confirmed a shortage');
    await tester.enterText(find.widgetWithText(TextField, 'Manager username'), 'manager');
    await tester.enterText(find.widgetWithText(TextField, 'Manager password'), 'test-password');
    await tester.pumpAndSettle();
    await tester.tap(approve);
    await tester.pumpAndSettle();

    expect(api.calls.last, 'registers/close/1');
    final body = api.bodies.single as Map;
    expect(body['amount'], 58);
    expect(body['opening_id'], 12);
    expect(body['expected_cash'], 60);
    expect(body['variance_reason'], 'Recount confirmed a shortage');
    expect(body['manager_username'], 'manager');
    expect(body['password'], 'test-password');
    expect(body['counts'], [
      {'value': 50.0, 'quantity': 1},
      {'value': 5.0, 'quantity': 1},
      {'value': 2.0, 'quantity': 1},
      {'value': 1.0, 'quantity': 1},
    ]);
    expect(find.text('Expected cash'), findsOneWidget);
    expect(find.text('Counted cash'), findsOneWidget);
    expect(find.text(r'$2.00 short'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('closing with nothing counted asks first', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    final api = RegisterApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(api), appProvider.overrideWith(RegisterApp.new)],
        child: MaterialApp(
          theme: buildTheme(palette: StorePalette.defaultLight, brightness: Brightness.light, radius: 12),
          home: const RegisterScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close the register'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('close-register')));
    await tester.pumpAndSettle();
    expect(find.text('Close Till 1?'), findsOneWidget);
    expect(find.text('Nothing was counted.'), findsOneWidget);
    await tester.tap(find.text('Keep counting'));
    await tester.pumpAndSettle();
    expect(api.bodies, isEmpty);
  });
}
