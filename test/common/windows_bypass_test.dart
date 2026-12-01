import 'package:flutter_test/flutter_test.dart';
import 'package:proxy/proxy.dart';

void main() {
  group('windowsBypassList', () {
    test('adds the single-label intranet token', () {
      expect(windowsBypassList(['localhost']), ['localhost', '<local>']);
    });

    test('strips trailing slashes', () {
      expect(windowsBypassList(['nas/']), ['nas', '<local>']);
    });

    test('brackets a bare IPv6 literal', () {
      expect(windowsBypassList(['fe80::1']), ['[fe80::1]', '<local>']);
    });

    test('deduplicates entries', () {
      expect(windowsBypassList(['127.*', '127.*', '']), ['127.*', '<local>']);
    });
  });
}
