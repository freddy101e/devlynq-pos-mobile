import 'package:devlynq_pos/core/models.dart';
import 'package:devlynq_pos/features/shell/home_shell.dart';
import 'package:flutter_test/flutter_test.dart';

/// More → Search: finds areas by name or group, like the website's menu search.
void main() {
  AppModule area(String key, String group, String label) => AppModule(key: key, group: group, label: label, icon: key, type: 'list');

  final areas = [
    area('unpaid-orders', 'Sales', 'Unpaid orders'),
    area('customers', 'Sales', 'Customers'),
    area('products', 'Inventory', 'Products'),
    area('transactions', 'Money', 'Expenses'),
    area('payment-types', 'Settings', 'Payment types'),
    area('taxes', 'Settings', 'Taxes'),
  ];

  List<String> keys(String query) => [for (final m in searchModules(areas, query)) m.key];

  test('nothing is listed for an empty search', () {
    expect(searchModules(areas, '   '), isEmpty);
  });

  test('names starting with the search come first, then the rest in menu order', () {
    expect(keys('pa'), ['payment-types', 'unpaid-orders']);
  });

  test('a group name finds its areas and every word must match', () {
    expect(keys('settings'), ['payment-types', 'taxes']);
    expect(keys('settings tax'), ['taxes']);
    expect(keys('MONEY'), ['transactions']);
    expect(keys('nothing here'), isEmpty);
  });
}
