import 'package:dio/dio.dart';
import 'package:fl_clash/manager/android_staged_update.dart';
import 'package:fl_clash/manager/app_update_manager.dart';
import 'package:fl_clash/manager/in_app_update_dialog.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';

const _version = '1.4.4';
const _arm64 = 'LieNetwork-$_version-android-arm64-v8a.apk';
const _x64 = 'LieNetwork-$_version-android-x86_64.apk';
const _universal = 'LieNetwork.apk';
const _digest =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
const _other =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _channel = MethodChannel('staged-update-test');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('chooses signed release filename by native ABI order', () {
    const sums = '$_digest  $_universal\n$_other  $_arm64\n$_digest *$_x64\n';
    final arm = selectAndroidUpdateAsset(_version, [
      'arm64-v8a',
      'x86_64',
    ], sums);
    final x64 = selectAndroidUpdateAsset(_version, [
      'x86_64',
      'arm64-v8a',
    ], sums);

    expect(arm, (name: _arm64, sha256: _other));
    expect(x64, (name: _x64, sha256: _digest));
    expect(selectAndroidUpdateAsset(_version, ['armeabi-v7a'], sums), (
      name: _universal,
      sha256: _digest,
    ));
  });

  test('only accepts anchored release names and unambiguous digests', () {
    expect(
      selectAndroidUpdateAsset(_version, [
        'x86_64',
      ], '$_digest  $_x64\n$_other  $_x64\n'),
      isNull,
    );
    expect(
      selectAndroidUpdateAsset(_version, ['../../foo'], '$_digest  foo.apk'),
      isNull,
    );
    for (final version in ['v1.4.4', '1.4.4-dev', '1.4.4/..', '1.4.4\n']) {
      expect(androidUpdateChecksumsUri(version), isNull);
    }
    expect(
      androidUpdateChecksumsUri(_version).toString(),
      'https://github.com/lie2srvv/LieNetwork/releases/download/v1.4.4/LieNetwork-1.4.4-SHA256SUMS',
    );
  });

  test('legacy manifest still provides the release version', () {
    final manifest = AppUpdateInfo.fromPlatformJson({
      'version': _version,
      'releaseNotes': 'Legacy flat release info',
    });
    expect(manifest.version, _version);
    expect(manifest.releaseNotes, 'Legacy flat release info');
    expect(androidUpdateChecksumsUri(manifest.version), isNotNull);
  });

  test(
    'Later suppresses repetition; notification can intentionally reopen',
    () {
      final policy = AndroidReadyPrompt();
      expect(
        policy.take(
          version: _version,
          notificationTap: false,
          skippedVersion: _version,
        ),
        isFalse,
      );
      expect(
        policy.take(
          version: _version,
          notificationTap: true,
          skippedVersion: _version,
        ),
        isTrue,
      );
      expect(
        policy.take(
          version: _version,
          notificationTap: false,
          skippedVersion: null,
        ),
        isFalse,
      );
      expect(
        policy.take(
          version: '1.4.5',
          notificationTap: false,
          skippedVersion: _version,
        ),
        isTrue,
      );
    },
  );

  test(
    'verifies metadata before enqueue; no install or cancel on close',
    () async {
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var state = 'downloading';
      messenger.setMockMethodCallHandler(_channel, (call) async {
        calls.add(call);
        return switch (call.method) {
          'updaterAbis' => ['x86_64'],
          'updaterStart' || 'updaterState' => {
            'version': _version,
            'state': state,
            if (state == 'downloading') ...{'received': 10, 'total': 100},
          },
          _ => null,
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
      final first = AndroidStagedUpdate(
        _channel,
        readChecksums: (_) async => '$_digest  $_x64',
      );
      await first.start(
        version: _version,
        notificationTitle: 'Ready',
        notificationAction: 'Update',
      );
      expect(calls.map((call) => call.method), ['updaterAbis', 'updaterStart']);
      expect(calls.last.arguments, {
        'version': _version,
        'name': _x64,
        'sha256': _digest,
        'title': 'Ready',
        'action': 'Update',
        'retry': false,
      });
      expect(first.value.received, 10);
      expect(await first.install(_version), 'notReady');
      first.dispose();

      state = 'ready';
      final second = AndroidStagedUpdate(_channel);
      addTearDown(second.dispose);
      await second.refresh();
      expect(second.value.phase, AndroidUpdatePhase.ready);
      expect(calls.map((call) => call.method), [
        'updaterAbis',
        'updaterStart',
        'updaterState',
      ]);
    },
  );

  test('missing valid checksum does not enqueue a download', () async {
    final calls = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call.method);
      return ['x86_64'];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
    final controller = AndroidStagedUpdate(
      _channel,
      readChecksums: (_) async => 'not a checksum',
    );
    addTearDown(controller.dispose);

    await controller.start(
      version: _version,
      notificationTitle: 'Ready',
      notificationAction: 'Update',
    );

    expect(calls, ['updaterAbis']);
    expect(controller.value.phase, AndroidUpdatePhase.error);
    expect(controller.value.error, 'checksum');
    expect(controller.value.canRetryMetadata(_version), isFalse);
  });

  test(
    'only transient metadata failures allow a quiet automatic retry',
    () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var checksumFetches = 0;
      messenger.setMockMethodCallHandler(_channel, (call) async {
        if (call.method == 'updaterAbis') return ['x86_64'];
        expect(call.method, 'updaterStart');
        expect((call.arguments as Map)['retry'], isTrue);
        return {'state': 'downloading', 'version': _version};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
      final controller = AndroidStagedUpdate(
        _channel,
        readChecksums: (uri) async {
          if (checksumFetches++ == 0) {
            throw DioException.connectionError(
              requestOptions: RequestOptions(path: uri.toString()),
              reason: 'offline',
            );
          }
          return '$_digest  $_x64';
        },
      );
      addTearDown(controller.dispose);

      await controller.start(
        version: _version,
        notificationTitle: 'Ready',
        notificationAction: 'Update',
      );
      expect(controller.value.canRetryMetadata(_version), isTrue);
      expect(controller.value.canRetryMetadata('1.4.5'), isFalse);
      await controller.start(
        version: _version,
        notificationTitle: 'Ready',
        notificationAction: 'Update',
        retry: true,
      );
      expect(checksumFetches, 2);
      expect(controller.value.phase, AndroidUpdatePhase.downloading);
    },
  );

  testWidgets('Later does not skip or cancel an active background download', (
    tester,
  ) async {
    final controller = AndroidStagedUpdate(_channel);
    addTearDown(controller.dispose);
    controller.value = const AndroidUpdateState(
      AndroidUpdatePhase.downloading,
      version: _version,
      received: 10,
      total: 100,
    );
    var skipped = false;
    await tester.pumpWidget(
      TestApp(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () {
              Navigator.of(context).push<void>(
                PageRouteBuilder<void>(
                  pageBuilder: (context, animation, secondaryAnimation) =>
                      InAppUpdateDialog(
                        updateInfo: const AppUpdateInfo(
                          version: _version,
                          downloadUrl: '',
                        ),
                        androidUpdate: controller,
                        onLater: () => skipped = true,
                      ),
                ),
              );
            },
            child: const Text('Open update'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open update'));
    await tester.pumpAndSettle();
    expect(find.text('10%'), findsOneWidget);
    expect(find.textContaining('continue in the background'), findsOneWidget);
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    expect(find.text('Open update'), findsOneWidget);
    expect(controller.value.phase, AndroidUpdatePhase.downloading);
    expect(skipped, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('ready update installs only after tap and explains permission', (
    tester,
  ) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var installs = 0;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      if (call.method == 'updaterInstall') {
        expect(call.arguments, {'version': _version});
        installs++;
        return 'permission';
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));

    final controller = AndroidStagedUpdate(_channel);
    addTearDown(controller.dispose);
    controller.value = const AndroidUpdateState(
      AndroidUpdatePhase.ready,
      version: _version,
    );
    await tester.pumpWidget(
      TestApp(
        child: InAppUpdateDialog(
          updateInfo: const AppUpdateInfo(version: _version, downloadUrl: ''),
          androidUpdate: controller,
        ),
      ),
    );
    expect(find.text('Install update'), findsOneWidget);
    expect(installs, 0);

    await tester.tap(find.text('Install update'));
    await tester.pumpAndSettle();
    expect(installs, 1);
    expect(
      find.textContaining('Allow LieNetwork to install unknown apps'),
      findsOneWidget,
    );
    expect(find.text('Install update'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(installs, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
