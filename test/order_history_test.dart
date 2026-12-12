import 'package:devlynq_pos/core/models.dart';
import 'package:devlynq_pos/features/orders/order_history.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const money = Currency();

  test('describes item changes like the web History tab', () {
    expect(describeChange({'type': 'added', 'name': 'Latte', 'unit': 'Large', 'after_quantity': 2, 'after_total': 9}, money), 'Added 2× Latte (Large) (\$9.00)');
    expect(describeChange({'type': 'removed', 'name': 'Muffin', 'unit': null, 'before_quantity': 1.5, 'before_total': 4.5}, money), 'Removed 1.5× Muffin (\$4.50)');
    expect(describeChange({'type': 'quantity', 'name': 'Tea', 'unit': '', 'before_quantity': 1, 'after_quantity': 3}, money), 'Tea: quantity 1 → 3');
    expect(describeChange({'type': 'price', 'name': 'Tea', 'before_total': 3, 'after_total': 2.5}, money), 'Tea: price \$3.00 → \$2.50');
  });

  test('describes order fields', () {
    expect(describeChange({'type': 'field', 'field': 'discount', 'before': 0, 'after': 1.25}, money), 'Discount: \$0.00 → \$1.25');
    expect(describeChange({'type': 'field', 'field': 'title', 'before': null, 'after': 'Table 4'}, money), 'Name or table: none → Table 4');
    expect(describeChange({'type': 'field', 'field': 'type', 'before': 'takeaway', 'after': 'delivery'}, money), 'Type: Take Away → Delivery');
  });

  test('quantities drop trailing zeros', () {
    expect(formatQuantity(2.0), '2');
    expect(formatQuantity('0.125'), '0.125');
    expect(formatQuantity(10), '10');
  });
}
