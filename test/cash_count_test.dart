import 'package:devlynq_pos/core/models.dart';
import 'package:devlynq_pos/features/register/cash_count.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const money = Currency();

  test('a count adds up in cents', () {
    // 1 × $100 + 2 × $10 + 3 × $1 + 7 × 25¢ = $124.75
    expect(cashCountTotal({100: 1, 10: 2, 1: 3, 0.25: 7}), 124.75);
    expect(cashCountTotal({0.25: 3}), 0.75);
    expect(cashCountTotal({}), 0);
  });

  test('bills and coins are labelled like the web POS', () {
    expect(denominationLabel(100, money), r'$100');
    expect(denominationLabel(1, money), r'$1');
    expect(denominationLabel(0.25, money), '25¢');
  });

  test('over and short', () {
    expect(overShortText(0, money), 'Even');
    expect(overShortText(-1.5, money), r'$1.50 short');
    expect(overShortText(2, money), r'$2.00 over');
  });

  test('the session reads the store bills and coins, with a default for older servers', () {
    Map<String, dynamic> me(Map<String, dynamic> pos) => {
      'user': {'id': 1, 'username': 'a', 'roles': [], 'permissions': []},
      'modules': [],
      'pos': pos,
    };
    expect(
      Session.fromJson(
        me({
          'cash_denominations': [20, 5, 0.5],
        }),
      ).cashDenominations,
      [20.0, 5.0, 0.5],
    );
    expect(Session.fromJson(me({})).cashDenominations, defaultCashDenominations);
  });
}
