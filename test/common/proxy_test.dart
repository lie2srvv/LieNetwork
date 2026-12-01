import 'package:fl_clash/common/proxy.dart';
import 'package:fl_clash/models/models.dart' show ProxyState;
import 'package:flutter_test/flutter_test.dart';
import 'package:proxy/proxy.dart';

void main() {
  group('SystemProxyQueue', () {
    test('does not stop a proxy this run did not start', () async {
      final proxy = _FakeProxy();
      final queue = SystemProxyQueue(proxy);

      await queue.apply(_state(isStart: false, systemProxy: true));
      await queue.close();

      expect(proxy.calls, isEmpty);
    });

    test('starts and stops the proxy in order', () async {
      final proxy = _FakeProxy();
      final queue = SystemProxyQueue(proxy);

      await queue.apply(_state(isStart: true, systemProxy: true));
      await queue.apply(_state(isStart: true, systemProxy: false));

      expect(proxy.calls, ['start:7890', 'stop']);
    });

    test('close stops a proxy this run started', () async {
      final proxy = _FakeProxy();
      final queue = SystemProxyQueue(proxy);

      await queue.apply(_state(isStart: true, systemProxy: true));
      await queue.close();

      expect(proxy.calls, ['start:7890', 'stop']);
    });

    test('a late start after close does not run', () async {
      final proxy = _FakeProxy();
      final queue = SystemProxyQueue(proxy);

      await queue.close();
      await queue.apply(_state(isStart: true, systemProxy: true));

      expect(proxy.calls, isEmpty);
    });

    test(
      'a failed stop keeps the applied state for the next attempt',
      () async {
        final proxy = _FakeProxy()..stopResult = false;
        final queue = SystemProxyQueue(proxy);

        await queue.apply(_state(isStart: true, systemProxy: true));
        await queue.apply(_state(isStart: false, systemProxy: true));
        proxy.stopResult = true;
        await queue.close();

        expect(proxy.calls, ['start:7890', 'stop', 'stop']);
      },
    );
  });
}

ProxyState _state({required bool isStart, required bool systemProxy}) {
  return ProxyState(
    isStart: isStart,
    systemProxy: systemProxy,
    bassDomain: const [],
    port: 7890,
  );
}

class _FakeProxy extends Proxy {
  final calls = <String>[];
  bool stopResult = true;

  @override
  Future<bool> startProxy(
    int port, [
    List<String> bypassDomain = const [],
  ]) async {
    calls.add('start:$port');
    return true;
  }

  @override
  Future<bool> stopProxy() async {
    calls.add('stop');
    return stopResult;
  }
}
