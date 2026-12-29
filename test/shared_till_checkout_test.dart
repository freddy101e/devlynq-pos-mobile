import 'package:devlynq_pos/core/api.dart';
import 'package:devlynq_pos/core/app_state.dart';
import 'package:devlynq_pos/core/models.dart';
import 'package:devlynq_pos/core/theme.dart';
import 'package:devlynq_pos/features/pos/pay_sheet.dart';
import 'package:devlynq_pos/features/pos/pos_actions.dart';
import 'package:devlynq_pos/features/pos/pos_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _CheckoutApp extends AppController {
  Map<String, dynamic>? serverRegister;
  int refreshes = 0;

  Session _session(Map<String, dynamic>? register) => Session.fromJson({
    'user': {'id': 1, 'username': 'cashier'},
    'pos': {'registers': true},
    'register': register,
  });

  @override
  AppState build() => AppState(ready: true, session: _session(null));

  @override
  Future<void> refreshSession() async {
    refreshes++;
    state = state.copyWith(session: _session(serverRegister));
  }
}

class _CheckoutApi extends Api {
  _CheckoutApi(this.app) : super('https://example.test');

  final _CheckoutApp app;
  final orders = <Map<String, dynamic>>[];

  @override
  Future<T> post<T>(String path, [Object? data]) async {
    expect(path, 'orders');
    orders.add(data as Map<String, dynamic>);
    if (orders.length == 1) {
      app.serverRegister = null;
      throw ApiException('This register is closed.', status: 422);
    }
    return {
          'data': {
            'order': {
              'id': 31,
              'code': '031',
              'payment_status': 'paid',
              'total': 12,
            },
          },
        }
        as T;
  }
}

Map<String, dynamic> _sharedTill(int id) => {
  'id': id,
  'name': 'Main',
  'shareable': true,
  'used_by': 2,
  'can_close': false,
  'can_move_cash': false,
};

void main() {
  testWidgets(
    'checkout refreshes the shared till and keeps the cart when it closes',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final app = _CheckoutApp();
      final api = _CheckoutApi(app);
      final container = ProviderContainer(
        overrides: [
          appProvider.overrideWith(() => app),
          apiProvider.overrideWithValue(api),
          paymentTypesProvider.overrideWith(
            (ref) async => const [
              PaymentType(identifier: 'cash-payment', label: 'Cash'),
            ],
          ),
        ],
      );
      addTearDown(container.dispose);
      const unit = UnitOption(
        id: 7,
        unitId: 3,
        name: '16oz',
        price: 12,
        stock: 10,
      );
      const product = PosProduct(
        id: 5,
        name: 'Mango Chamoyada',
        categoryId: 1,
        units: [unit],
      );
      container.read(cartProvider.notifier).add(product, unit);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: buildTheme(
              palette: StorePalette.defaultLight,
              brightness: Brightness.light,
              radius: 12,
            ),
            home: const PaySheet(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(container.read(appProvider).session!.register, isNull);
      app.serverRegister = _sharedTill(4);
      Future<void> completeSale() async {
        await tester.tap(find.text('Complete sale'));
        await tester.pumpAndSettle();
      }

      await completeSale();
      expect(api.orders.single['register_id'], 4);
      expect(api.orders.single.containsKey('author'), isFalse);
      expect(api.orders.single.containsKey('user_id'), isFalse);
      expect(app.refreshes, 2);
      expect(find.text('This register is closed.'), findsOneWidget);
      expect(container.read(cartProvider).lines.single.name, 'Mango Chamoyada');

      await completeSale();
      expect(api.orders, hasLength(1));
      expect(
        find.textContaining('No cash register is available'),
        findsOneWidget,
      );
      expect(container.read(cartProvider).lines, hasLength(1));

      app.serverRegister = _sharedTill(8);
      await completeSale();
      expect(api.orders.map((order) => order['register_id']), [4, 8]);
      expect(container.read(cartProvider).isEmpty, isTrue);
      expect(find.text('Sale complete'), findsOneWidget);
    },
  );
}
