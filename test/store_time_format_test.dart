import 'package:devlynq_pos/core/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final evening = DateTime(2026, 12, 11, 19, 22);

  tearDown(() => storeTimeFormat = null);

  test('the store info carries the store clock', () {
    final info = StoreInfo.fromJson({'name': 'Mix and Sip', 'time_format': '12'}, fallbackUrl: 'http://store.test');
    expect(info.timeFormat, '12');
    expect(StoreInfo.fromJson(info.toJson()).timeFormat, '12');
    expect(StoreInfo.fromJson({'name': 'Older store'}).timeFormat, isNull);
  });

  test('times follow the store clock', () {
    storeTimeFormat = '12';
    expect(formatTime(evening), '7:22 PM');
    expect(formatHour(evening), '7 PM');

    storeTimeFormat = '24';
    expect(formatTime(evening), '19:22');
    expect(formatHour(evening), '19:00');
  });

  test('order dates use the store clock', () {
    storeTimeFormat = '24';
    expect(shortDate('2026-11-28T16:29:29'), 'Nov 28, 16:29');
  });
}
