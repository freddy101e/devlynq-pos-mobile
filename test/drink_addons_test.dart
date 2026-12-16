import 'package:devlynq_pos/core/app_state.dart';
import 'package:devlynq_pos/core/models.dart';
import 'package:devlynq_pos/features/pos/addons.dart';
import 'package:devlynq_pos/features/pos/pos_models.dart';
import 'package:devlynq_pos/printing/printer.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'order_fixtures.dart';

CartController newCart() {
  final container = ProviderContainer(
    overrides: [appProvider.overrideWith(FixtureAppController.new)],
  );
  addTearDown(container.dispose);
  container.read(cartProvider);
  return container.read(cartProvider.notifier);
}

void main() {
  const unit = UnitOption(id: 7, unitId: 3, name: 'Large', price: 8, stock: 0);
  const product = PosProduct(
    id: 5,
    name: 'Latte',
    categoryId: 1,
    units: [unit],
  );
  const oat = CartAddon(optionId: 11, name: 'Oat', price: 1);
  const shot2 = CartAddon(
    optionId: 12,
    name: 'Extra shot',
    price: 1.5,
    quantity: 2,
  );

  test('the session reads the store features', () {
    final session = Session.fromJson({
      'user': {'id': 1, 'username': 'ana'},
      'pos': {
        'features': {'addons': true, 'barista_ticket': true},
      },
    });
    expect(session.addonsOn, isTrue);
    expect(session.baristaTicket, isTrue);
    expect(
      Session.fromJson({
        'user': {'id': 1, 'username': 'ana'},
      }).addonsOn,
      isFalse,
    );
  });

  test('add-on groups come with the product when the store sends them', () {
    final p = PosProduct.fromJson({
      'id': 5,
      'name': 'Latte',
      'unit_quantities': const [],
      'addon_groups': [
        {
          'id': 1,
          'name': 'Milk',
          'selection': 'one',
          'min_choices': 1,
          'max_choices': 1,
          'max_per_option': 1,
          'options': [
            {'id': 11, 'name': 'Oat', 'price': '1.00', 'is_default': true},
          ],
        },
      ],
    });
    expect(p.addonGroups!.single.required, isTrue);
    expect(p.addonGroups!.single.options.single.isDefault, isTrue);
    expect(PosProduct.fromJson({'id': 5, 'name': 'Tea'}).addonGroups, isNull);
  });

  test(
    'add-ons raise the price, keep lines apart and go out with the order',
    () {
      final cart = newCart();
      cart.add(product, unit, addons: const [oat, shot2]);
      cart.add(product, unit, addons: const [shot2, oat]);
      cart.add(product, unit);

      expect(cart.state.lines, hasLength(2));
      final withAddons = cart.state.lines.first;
      expect(withAddons.quantity, 2);
      expect(withAddons.price, 12); // 8 + 1 + 1.5×2
      expect(cart.state.total, 32);

      final order = withAddons.toOrder();
      expect(order['unit_price'], 12);
      expect(order['addons'], [
        {'option_id': 11, 'quantity': 1},
        {'option_id': 12, 'quantity': 2},
      ]);

      // Dropping the add-ons merges it into the plain line, at the plain price.
      cart.setAddons(withAddons.key, const []);
      expect(cart.state.lines, hasLength(1));
      expect(cart.state.lines.single.quantity, 3);
      expect(cart.state.lines.single.price, 8);
    },
  );

  test('a reopened order keeps its add-ons', () {
    final cart = newCart();
    cart.loadOrder({
      'id': 9,
      'code': 'A9',
      'products': [
        {
          'product_id': 5,
          'unit_quantity_id': 7,
          'unit_id': 3,
          'name': 'Latte',
          'unit': 'Large',
          'quantity': 1,
          'unit_price': 9,
          'addons': [
            {
              'option_id': 11,
              'name': 'Oat',
              'price': 1,
              'quantity': 1,
              'group_name': 'Milk',
            },
          ],
        },
      ],
    });
    final line = cart.state.lines.single;
    expect(line.addons.single.name, 'Oat');
    expect(line.price, 9);
    expect(line.toOrder()['addons'], [
      {'option_id': 11, 'quantity': 1},
    ]);
  });

  test('the barista ticket prints drinks bold and add-ons under them', () {
    final lines = ReceiptLayout(32).barista({
      'header': ['#A9', 'Dec 15'],
      'lines': ['2× Latte (Large)', '   + Oat', '   + Extra shot ×2'],
      'note': 'No sugar',
    });
    final texts = lines.map((l) => l.text).toList();
    expect(
      texts,
      containsAllInOrder(['#A9', '2× Latte (Large)', '   + Oat', 'No sugar']),
    );
    expect(lines.firstWhere((l) => l.text == '2× Latte (Large)').bold, isTrue);
    expect(lines.firstWhere((l) => l.text == '   + Oat').bold, isFalse);
  });
}
