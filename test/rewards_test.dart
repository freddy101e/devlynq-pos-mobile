import 'package:devlynq_pos/core/app_state.dart';
import 'package:devlynq_pos/core/models.dart';
import 'package:devlynq_pos/features/pos/addons.dart';
import 'package:devlynq_pos/features/pos/pos_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'order_fixtures.dart';

/// Store Settings → Features → Rewards: free items and the loyalty card question.
void main() {
  late ProviderContainer container;
  late CartController cart;
  const unit = UnitOption(id: 7, unitId: 3, name: '16oz', price: 12, stock: 0);
  const product = PosProduct(id: 5, name: 'Mango Chamoyada', categoryId: 1, units: [unit]);

  setUp(() {
    container = ProviderContainer(overrides: [appProvider.overrideWith(FixtureAppController.new)]);
    container.read(cartProvider);
    cart = container.read(cartProvider.notifier);
  });
  tearDown(() => container.dispose());

  Cart state() => container.read(cartProvider);

  test('the session reads the rewards switches', () {
    final session = Session.fromJson({
      'user': {'id': 1, 'username': 'ana'},
      'pos': {
        'features': {'free_items': true, 'loyalty_cards': true},
      },
    });
    expect(session.freeItemsOn, isTrue);
    expect(session.loyaltyCardsOn, isTrue);
    final older = Session.fromJson({
      'user': {'id': 1, 'username': 'ana'},
    });
    expect(older.freeItemsOn, isFalse);
    expect(older.loyaltyCardsOn, isFalse);
  });

  test('making part of a line free splits it and only paid units count', () {
    cart.add(product, unit, quantity: 3);
    cart.makeFree(state().lines.single.key, 'loyalty_card', quantity: 1);

    expect(state().lines, hasLength(2));
    expect(state().lines[0].quantity, 2);
    expect(state().lines[0].isFree, isFalse);
    expect(state().lines[1].quantity, 1);
    expect(state().lines[1].freeReason, 'loyalty_card');
    expect(state().lines[1].price, 12, reason: 'the regular price is kept for "was"');
    expect(state().total, 24);

    // A new drink joins the paid line, never the free one.
    cart.add(product, unit);
    expect(state().lines[0].quantity, 3);
    expect(state().lines[1].quantity, 1);

    final order = state().toOrder();
    final lines = order['products'] as List;
    expect(lines[0]['complimentary_reason'], isNull);
    expect(lines[1]['complimentary_reason'], 'loyalty_card');
    expect(lines[1]['unit_price'], 0);
    expect(lines[1]['total_price'], 0);
    expect(order['total'], 36);
  });

  test('charging a free line again joins it back to the paid one', () {
    cart.add(product, unit, quantity: 2);
    cart.makeFree(state().lines.single.key, 'birthday', quantity: 1);
    cart.makeFree(state().lines[1].key, null);

    expect(state().lines, hasLength(1));
    expect(state().lines.single.quantity, 2);
    expect(state().total, 24);
  });

  test('a whole line can be made free, with its add-ons', () {
    cart.add(product, unit, addons: const [CartAddon(optionId: 11, name: 'Oat', price: 1)]);
    cart.makeFree(state().lines.single.key, 'birthday', quantity: 1);

    expect(state().lines.single.isFree, isTrue);
    expect(state().lines.single.price, 13);
    expect(state().total, 0);
  });

  test('the loyalty card answer goes out with the order and comes back with it', () {
    cart.add(product, unit);
    expect(state().toOrder().containsKey('loyalty_card_status'), isFalse);

    cart.setLoyaltyCard('given');
    expect(state().toOrder()['loyalty_card_status'], 'given');

    cart.loadOrder({
      'id': 9,
      'code': '261216-002',
      'loyalty_card_status': 'received',
      'products': [
        {'id': 1, 'product_id': 5, 'unit_quantity_id': 7, 'unit_id': 3, 'name': 'Mango Chamoyada', 'quantity': 1, 'unit_price': 0, 'complimentary_reason': 'loyalty_card', 'complimentary_unit_price': 12},
        {'id': 2, 'product_id': 5, 'unit_quantity_id': 7, 'unit_id': 3, 'name': 'Mango Chamoyada', 'quantity': 2, 'unit_price': 12},
      ],
    });
    expect(state().loyaltyCard, 'received');
    expect(state().lines[0].freeReason, 'loyalty_card');
    expect(state().lines[0].price, 12);
    expect(state().lines[1].isFree, isFalse);
    expect(state().total, 24);
  });
}
