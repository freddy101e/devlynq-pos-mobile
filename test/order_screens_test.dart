import 'package:devlynq_pos/core/app_state.dart';
import 'package:devlynq_pos/core/theme.dart';
import 'package:devlynq_pos/features/orders/order_detail_screen.dart';
import 'package:devlynq_pos/features/orders/orders_screen.dart';
import 'package:devlynq_pos/features/orders/order_workflows.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'order_fixtures.dart';

Widget fixtureApp(
  Widget home,
  FixtureOrderApi api, {
  Brightness brightness = Brightness.light,
  double scale = 1,
}) => ProviderScope(
  overrides: [
    apiProvider.overrideWithValue(api),
    appProvider.overrideWith(FixtureAppController.new),
  ],
  child: MaterialApp(
    theme: buildTheme(
      palette: brightness == Brightness.light
          ? StorePalette.defaultLight
          : StorePalette.defaultDark,
      brightness: brightness,
      radius: 12,
    ),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: home,
  ),
);

void main() {
  testWidgets(
    'order list keeps the date filter visible and ignores stale filter responses',
    (tester) async {
      final api = FixtureOrderApi()..deferLists = true;
      await tester.pumpWidget(fixtureApp(const OrdersScreen(), api));
      await tester.pump();
      expect(find.text('Today'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Paid'));
      await tester.pump();
      expect(api.pendingLists, hasLength(2));
      api.pendingLists[1].complete({
        'data': [
          {...sampleOrder, 'code': 'CURRENT'},
        ],
        'current_page': 1,
        'last_page': 1,
        'total': 1,
      });
      await tester.pumpAndSettle();
      api.pendingLists[0].complete({
        'data': [
          {...sampleOrder, 'code': 'STALE'},
        ],
        'current_page': 1,
        'last_page': 1,
        'total': 1,
      });
      await tester.pumpAndSettle();
      expect(find.text('CURRENT'), findsOneWidget);
      expect(find.text('STALE'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  for (final brightness in Brightness.values) {
    for (final width in [320.0, 768.0]) {
      testWidgets('order tabs fit $brightness at $width with larger text', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          fixtureApp(
            const OrderDetailScreen(orderId: 1),
            FixtureOrderApi(),
            brightness: brightness,
            scale: 1.3,
          ),
        );
        await tester.pumpAndSettle();
        for (final label in [
          'Details',
          'Payments',
          'Returns',
          'Installments',
          'History',
        ]) {
          final tab = find.widgetWithText(Tab, label);
          await tester.ensureVisible(tab);
          await tester.tap(tab);
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: '$label overflow at $width',
          );
        }
      });
    }
  }

  testWidgets('payment history uses the server payment label', (tester) async {
    await tester.pumpWidget(
      fixtureApp(const OrderDetailScreen(orderId: 1), FixtureOrderApi()),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Tab, 'Payments'));
    await tester.pumpAndSettle();
    expect(find.text('Cash'), findsOneWidget);
    expect(find.text('cash-payment'), findsNothing);
  });

  testWidgets(
    'refund requires a valid quantity and confirmation before sending a request',
    (tester) async {
      final api = FixtureOrderApi();
      var changes = 0;
      await tester.pumpWidget(
        fixtureApp(
          Scaffold(
            body: RefundOrderSheet(
              order: sampleOrder,
              onChanged: () => changes++,
            ),
          ),
          api,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      final quantity = find.byKey(const ValueKey('refund-quantity-11'));
      await tester.enterText(quantity, '3');
      final payment = find.byType(DropdownButtonFormField<String>).last;
      await tester.ensureVisible(payment);
      await tester.tap(payment);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cash').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Review refund'));
      await tester.tap(find.text('Review refund'));
      await tester.pumpAndSettle();
      expect(api.calls, isEmpty);
      expect(find.text('Confirm refund?'), findsNothing);
      await tester.ensureVisible(quantity);
      await tester.enterText(quantity, '1');
      await tester.ensureVisible(find.text('Review refund'));
      await tester.tap(find.text('Review refund'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(api.calls, isEmpty);
      await tester.tap(find.text('Review refund'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(api.calls, hasLength(1));
      expect(api.calls.single.path, 'orders/1/refund');
      expect((api.calls.single.data as Map)['products'], [
        {
          'id': 11,
          'quantity': 1.0,
          'condition': 'unspoiled',
          'description': '',
        },
      ]);
      expect(changes, 1);
    },
  );

  testWidgets('installment form validates the available schedule balance', (
    tester,
  ) async {
    final api = FixtureOrderApi();
    await tester.pumpWidget(
      fixtureApp(
        Scaffold(
          body: OrderInstallmentsSection(order: sampleOrder, onChanged: () {}),
        ),
        api,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add installment'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '11');
    await tester.tap(find.text('Review installment'));
    await tester.pumpAndSettle();
    expect(
      find.text('Enter an amount within the unscheduled balance.'),
      findsOneWidget,
    );
    expect(api.calls, isEmpty);
    await tester.enterText(find.byType(TextFormField), '10');
    await tester.tap(find.text('Review installment'));
    await tester.pumpAndSettle();
    expect(find.text('Save installment?'), findsOneWidget);
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(api.calls.single.path, 'orders/1/instalments');
    expect((api.calls.single.data as Map)['instalment']['amount'], 10.0);
  });

  testWidgets('unauthorized and paid installment actions are absent', (
    tester,
  ) async {
    final order = {
      ...sampleOrder,
      'abilities': <String, dynamic>{},
      'instalments': [
        {'id': 31, 'date': '2026-12-12', 'amount': 20, 'paid': true},
      ],
    };
    await tester.pumpWidget(
      fixtureApp(
        Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                OrderRefundSection(order: order, onChanged: () {}),
                OrderInstallmentsSection(order: order, onChanged: () {}),
              ],
            ),
          ),
        ),
        FixtureOrderApi(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Start a return'), findsNothing);
    expect(find.text('Add installment'), findsNothing);
    expect(find.byTooltip('Installment actions'), findsNothing);
  });

  testWidgets('installment payment is confirmed and uses the selected method', (
    tester,
  ) async {
    final api = FixtureOrderApi();
    await tester.pumpWidget(
      fixtureApp(
        Scaffold(
          body: OrderInstallmentsSection(order: sampleOrder, onChanged: () {}),
        ),
        api,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Installment actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Take payment'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cash').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(api.calls, isEmpty);
    expect(find.text('Confirm payment?'), findsOneWidget);
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(api.calls.single.path, 'orders/1/instalments/31/pay');
    expect(api.calls.single.data, {'payment_type': 'cash-payment'});
  });

  testWidgets(
    'a refused installment mutation shows an error and allows retry',
    (tester) async {
      final api = FixtureOrderApi()..failWrites = true;
      await tester.pumpWidget(
        fixtureApp(
          Scaffold(
            body: OrderInstallmentsSection(
              order: sampleOrder,
              onChanged: () {},
            ),
          ),
          api,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Installment actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(find.text('The store refused this change.'), findsOneWidget);
      expect(
        tester
            .widget<PopupMenuButton<String>>(
              find.byType(PopupMenuButton<String>),
            )
            .enabled,
        isTrue,
      );
      expect(api.calls.single.method, 'DELETE');
    },
  );
}
