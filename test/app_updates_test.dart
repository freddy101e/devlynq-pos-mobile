import 'package:devlynq_pos/core/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the store info reads the newest app the store offers', () {
    final info = StoreInfo.fromJson({
      'name': 'Mix and Sip POS',
      'url': 'https://mix-and-sip-pos.devlynq.com',
      'latest_app': {'version': '1.0.5', 'size': 74134528, 'download_url': 'https://mix-and-sip-pos.devlynq.com/app/android'},
    });

    expect(info.latestApp?.version, '1.0.5');
    expect(info.latestApp?.downloadUrl, 'https://mix-and-sip-pos.devlynq.com/app/android');
    expect(info.latestApp?.sizeLabel, '70.7 MB');
    expect(StoreInfo.fromJson(info.toJson()).latestApp?.version, '1.0.5');
  });

  test('older stores and bad values mean no update is offered', () {
    expect(StoreInfo.fromJson({'name': 'Old store'}).latestApp, isNull);
    expect(StoreInfo.fromJson({'name': 'x', 'latest_app': null}).latestApp, isNull);
    expect(LatestApp.fromJson({'version': 'latest', 'download_url': 'https://x/app/android'}), isNull);
    expect(LatestApp.fromJson({'version': '1.0.5', 'download_url': 'javascript:alert(1)'}), isNull);
  });

  test('an update is offered only for a newer version', () {
    const latest = LatestApp(version: '1.0.10', downloadUrl: 'https://x/app/android');

    expect(latest.newerThan('1.0.4'), isTrue);
    expect(latest.newerThan('1.0.9'), isTrue);
    expect(latest.newerThan('1.0.10'), isFalse);
    expect(latest.newerThan('1.1.0'), isFalse);
  });
}
