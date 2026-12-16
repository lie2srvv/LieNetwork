import 'dart:convert';
import 'dart:typed_data';

import 'package:fl_clash/common/subscription.dart';
import 'package:test/test.dart';

void main() {
  group('LieNet hosts and urls', () {
    test('matches lie2srvv and liesub domains only', () {
      expect(isLieNetHost('lie2srvv.com'), isTrue);
      expect(isLieNetHost('connect.liesub.link'), isTrue);
      expect(isLieNetHost('liesub.link:443'), isTrue);
      expect(isLieNetHost('evil-lie2srvv.com'), isFalse);
      expect(isLieNetHost('example.com'), isFalse);
    });

    test('validates subscription urls', () {
      expect(
        isValidLieNetSubscriptionUrl('https://connect.lie2srvv.com/sub/abc'),
        isTrue,
      );
      expect(isValidLieNetSubscriptionUrl('liesub.link/sub/abc'), isTrue);
      expect(isValidLieNetSubscriptionUrl('https://lie2srvv.com/'), isFalse);
      expect(
        isValidLieNetSubscriptionUrl('https://example.com/sub/abc'),
        isFalse,
      );
    });

    test('extracts urls from clipboard text', () {
      expect(
        extractLieNetUrl(
          'Моя подписка: https://connect.liesub.link/sub/token123 спасибо',
        ),
        'https://connect.liesub.link/sub/token123',
      );
      expect(
        extractLieNetUrl('connect.lie2srvv.com/sub/token123'),
        'https://connect.lie2srvv.com/sub/token123',
      );
      expect(extractLieNetUrl('https://example.com/sub/token'), isNull);
    });
  });

  test('detects proxies in subscription yaml', () {
    final withProxy = Uint8List.fromList(
      utf8.encode('proxies:\n  - name: a\n    type: ss\n'),
    );
    final withProvider = Uint8List.fromList(
      utf8.encode('proxy-providers:\n  main:\n    type: http\n'),
    );
    final empty = Uint8List.fromList(utf8.encode('proxies: []\n'));
    expect(checkHasProxies(withProxy), isTrue);
    expect(checkHasProxies(withProvider), isTrue);
    expect(checkHasProxies(empty), isFalse);
  });
}
