import 'dart:convert';
import 'dart:typed_data';

import 'package:fl_clash/common/subscription.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LieNet Subscription URL validation', () {
    test(
      'accepts valid LieNet URLs with various *.lie2srvv.com subdomains',
      () {
        expect(
          isValidLieNetSubscriptionUrl(
            'https://vpn.lie2srvv.com/sub/abcdef123',
          ),
          isTrue,
        );
        expect(
          isValidLieNetSubscriptionUrl('https://sub.lie2srvv.com/abcdef123'),
          isTrue,
        );
        expect(
          isValidLieNetSubscriptionUrl(
            'https://panel.lie2srvv.com/api/v1/client/subscribe?token=xyz',
          ),
          isTrue,
        );
        expect(
          isValidLieNetSubscriptionUrl(
            'https://node1.vpn.lie2srvv.com/user/config',
          ),
          isTrue,
        );
        expect(
          isValidLieNetSubscriptionUrl('http://custom.lie2srvv.com/sub'),
          isTrue,
        );
        expect(
          isValidLieNetSubscriptionUrl('https://lie2srvv.com/sub/profile'),
          isTrue,
        );
      },
    );

    test('accepts valid LieNet URLs with various *.liesub.link subdomains', () {
      expect(
        isValidLieNetSubscriptionUrl(
          'https://connect.liesub.link/sub/abcdef123',
        ),
        isTrue,
      );
      expect(
        isValidLieNetSubscriptionUrl('https://sub.liesub.link/abcdef123'),
        isTrue,
      );
      expect(
        isValidLieNetSubscriptionUrl(
          'https://vpn.liesub.link/api/v1/client/subscribe?token=xyz',
        ),
        isTrue,
      );
      expect(
        isValidLieNetSubscriptionUrl(
          'https://node1.connect.liesub.link/user/config',
        ),
        isTrue,
      );
      expect(
        isValidLieNetSubscriptionUrl('http://custom.liesub.link/sub'),
        isTrue,
      );
      expect(
        isValidLieNetSubscriptionUrl('https://liesub.link/sub/profile'),
        isTrue,
      );
      expect(
        isValidLieNetSubscriptionUrl('HTTPS://CONNECT.LIESUB.LINK/sub/key'),
        isTrue,
      );
    });

    test('rejects invalid, external, or root URLs', () {
      expect(isValidLieNetSubscriptionUrl('https://vpn.lie2srvv.com'), isFalse);
      expect(
        isValidLieNetSubscriptionUrl('https://vpn.lie2srvv.com/'),
        isFalse,
      );
      expect(isValidLieNetSubscriptionUrl('https://sub.lie2srvv.com'), isFalse);
      expect(isValidLieNetSubscriptionUrl('https://google.com/test'), isFalse);
      expect(
        isValidLieNetSubscriptionUrl('https://fake-lie2srvv.com/sub/123'),
        isFalse,
      );
      expect(
        isValidLieNetSubscriptionUrl('https://notlie2srvv.com/sub/123'),
        isFalse,
      );
      expect(
        isValidLieNetSubscriptionUrl(
          'https://lie2srvv.com.attacker.com/sub/123',
        ),
        isFalse,
      );
      expect(
        isValidLieNetSubscriptionUrl('https://liesub.link.attacker.com/sub/1'),
        isFalse,
      );
      expect(
        isValidLieNetSubscriptionUrl('https://notliesub.link/sub/123'),
        isFalse,
      );
      expect(
        isValidLieNetSubscriptionUrl('https://fake-liesub.link/sub/123'),
        isFalse,
      );
      expect(isValidLieNetSubscriptionUrl('https://liesub.link'), isFalse);
      expect(
        isValidLieNetSubscriptionUrl('https://connect.liesub.link/'),
        isFalse,
      );
      expect(isValidLieNetSubscriptionUrl('not a url'), isFalse);
      expect(isValidLieNetSubscriptionUrl(''), isFalse);
    });
  });

  group('Extract LieNet URL from text/clipboard', () {
    test('finds url in mixed text with various subdomains', () {
      const text1 =
          'Here is your subscription: https://vpn.lie2srvv.com/mytoken please enjoy';
      expect(extractLieNetUrl(text1), 'https://vpn.lie2srvv.com/mytoken');

      const text2 = 'Your sub link: https://sub.lie2srvv.com/token123_abc';
      expect(extractLieNetUrl(text2), 'https://sub.lie2srvv.com/token123_abc');

      const textNoProto = 'Import profile: any-node.lie2srvv.com/sub/key';
      expect(
        extractLieNetUrl(textNoProto),
        'https://any-node.lie2srvv.com/sub/key',
      );

      const textLiesub =
          'Ваша подписка: https://connect.liesub.link/sub/user/key готово';
      expect(
        extractLieNetUrl(textLiesub),
        'https://connect.liesub.link/sub/user/key',
      );

      const textLiesubNoProto = 'Import: sub.liesub.link/token123_abc';
      expect(
        extractLieNetUrl(textLiesubNoProto),
        'https://sub.liesub.link/token123_abc',
      );
    });

    test('returns null for text without LieNet url', () {
      expect(extractLieNetUrl('hello world 123'), isNull);
      expect(extractLieNetUrl('https://other-vpn.com/sub'), isNull);
      expect(extractLieNetUrl('https://notlie2srvv.com/sub/token'), isNull);
      expect(extractLieNetUrl('https://notliesub.link/sub/token'), isNull);
    });
  });

  group('Subscription expiration', () {
    test('detects expired profile', () {
      final pastTimestamp =
          (DateTime.now().millisecondsSinceEpoch ~/ 1000) - 3600;
      final profile = Profile.normal(url: 'https://vpn.lie2srvv.com/sub123')
          .copyWith(subscriptionInfo: SubscriptionInfo(expire: pastTimestamp));
      expect(isSubscriptionExpired(profile), isTrue);
      expect(hasActiveLieNetSubscription(profile), isFalse);

      final status = getSubscriptionExpiryStatus(profile);
      expect(status.isExpired, isTrue);
      expect(status.dynamicWarningText, contains('истек'));
    });

    test('detects active profile', () {
      final futureTimestamp =
          (DateTime.now().millisecondsSinceEpoch ~/ 1000) + 86400 * 30;
      final profile = Profile.normal(
        url: 'https://vpn.lie2srvv.com/sub123',
      ).copyWith(subscriptionInfo: SubscriptionInfo(expire: futureTimestamp));
      expect(isSubscriptionExpired(profile), isFalse);
      expect(hasActiveLieNetSubscription(profile), isTrue);

      final status = getSubscriptionExpiryStatus(profile);
      expect(status.isExpired, isFalse);
      expect(status.isExpiringSoon, isFalse);
    });

    test('computes smart dynamic warning text for expiring subscription', () {
      // 2 days remaining
      final twoDaysTimestamp =
          (DateTime.now().millisecondsSinceEpoch ~/ 1000) + 86400 * 2 + 3600;
      final profile2Days = Profile.normal(
        url: 'https://vpn.lie2srvv.com/sub123',
      ).copyWith(subscriptionInfo: SubscriptionInfo(expire: twoDaysTimestamp));
      final status2Days = getSubscriptionExpiryStatus(profile2Days);
      expect(status2Days.isExpiringSoon, isTrue);
      expect(status2Days.remainingDays, 2);
      expect(status2Days.dynamicWarningText, contains('через 2 дня'));

      // 1 day remaining
      final oneDayTimestamp =
          (DateTime.now().millisecondsSinceEpoch ~/ 1000) + 86400 * 1 + 3600;
      final profile1Day = Profile.normal(
        url: 'https://vpn.lie2srvv.com/sub123',
      ).copyWith(subscriptionInfo: SubscriptionInfo(expire: oneDayTimestamp));
      final status1Day = getSubscriptionExpiryStatus(profile1Day);
      expect(status1Day.isExpiringSoon, isTrue);
      expect(status1Day.remainingDays, 1);
      expect(status1Day.dynamicWarningText, contains('через 1 день'));
    });
  });

  group('Proxy presence check in YAML', () {
    test('returns true when proxies exist', () {
      final yamlStr = '''
port: 7890
mode: rule
proxies:
  - name: "Node 1"
    type: vless
    server: 1.2.3.4
    port: 443
''';
      expect(checkHasProxies(Uint8List.fromList(utf8.encode(yamlStr))), isTrue);
    });

    test('returns true when proxy-providers exist', () {
      final yamlStr = '''
port: 7890
proxy-providers:
  provider1:
    type: http
    url: "https://example.com"
''';
      expect(checkHasProxies(Uint8List.fromList(utf8.encode(yamlStr))), isTrue);
    });

    test('returns false when proxies is empty or gibberish', () {
      final emptyProxies = '''
port: 7890
mode: rule
proxies: []
''';
      expect(
        checkHasProxies(Uint8List.fromList(utf8.encode(emptyProxies))),
        isFalse,
      );

      final gibberish = '<html><head><title>404</title></head></html>';
      expect(
        checkHasProxies(Uint8List.fromList(utf8.encode(gibberish))),
        isFalse,
      );
    });
  });
}
