import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:fl_clash/common/appimage_helper_install.dart';
import 'package:fl_clash/common/linux_elevation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('appimage-payload-test');
    final hashes = <String, String>{};
    for (final name in [
      'FlClashHelperService',
      'FlClashCore',
      'libconcord_tsnet.so',
    ]) {
      final bytes = utf8.encode('fixture $name');
      File('${root.path}/$name').writeAsBytesSync(bytes);
      hashes[name] = sha256.convert(bytes).toString();
    }
    File('${root.path}/manifest.json').writeAsStringSync(
      jsonEncode({
        'coreSha256': hashes['FlClashCore'],
        'artifactSha256': hashes,
        'files': [...hashes.keys, 'manifest.json'],
      }),
    );
  });

  tearDown(() => root.deleteSync(recursive: true));

  test(
    'fixed script and all four byte streams with exact digests and sizes',
    () async {
      final payload = await AppImageHelperPayload.fromBundle(root.path);
      expect(payload.arguments.take(4), [
        '/bin/sh',
        '-c',
        appImageInstallScript,
        'lienetwork-install',
      ]);
      expect(payload.files.length, 4);
      for (var i = 0; i < payload.files.length; i++) {
        final file = payload.files[i];
        expect(payload.arguments[4 + 2 * i], sha256.convert(file).toString());
        expect(payload.arguments[5 + 2 * i], file.length.toString());
      }
      expect(payload.arguments.join(' '), isNot(contains(root.path)));
    },
  );

  test('replacement, truncation or symlink refused before prompting', () async {
    final core = File('${root.path}/FlClashCore');
    core.writeAsStringSync('truncated');
    await expectLater(
      AppImageHelperPayload.fromBundle(root.path),
      throwsFormatException,
    );
    core.deleteSync();
    Link(core.path).createSync('${root.path}/FlClashHelperService');
    await expectLater(
      AppImageHelperPayload.fromBundle(root.path),
      throwsFormatException,
    );
  });

  test('old manifest cannot be used to elevate unverified artifact', () async {
    File('${root.path}/manifest.json').writeAsStringSync('{}');
    await expectLater(
      AppImageHelperPayload.fromBundle(root.path),
      throwsFormatException,
    );
  });

  group('explicit elevation', () {
    late LinuxElevation elevation;
    late AppImageHelperPayload payload;
    late List<String> calls;

    setUp(() async {
      payload = await AppImageHelperPayload.fromBundle(root.path);
      calls = [];
      elevation = LinuxElevation()
        ..confirmAppImageInstall = () async {
          calls.add('confirm');
          return true;
        }
        ..runPayload = (exe, args, data) async {
          calls.add(exe);
          expect(data, payload.files);
          return ProcessResult(0, 0, '', '');
        }
        ..run = (exe, args) async {
          calls.add('$exe ${args.join(' ')}');
          return ProcessResult(0, 1, '', '');
        }
        ..runWithInput = (exe, args, input) async {
          calls.add('password validation');
          expect(args, ['-S', '-p', '', '-v']);
          expect(input, 'secret\n');
          return ProcessResult(0, 0, '', '');
        }
        ..askPassword = () async => 'secret';
    });

    test('decline prevents any authorization or installation', () async {
      elevation.confirmAppImageInstall = () async => false;
      expect(await elevation.migrateAppImage(payload), isFalse);
      expect(calls, isEmpty);
    });

    test('polkit authorization never reaches sudo', () async {
      expect(await elevation.migrateAppImage(payload), isTrue);
      expect(calls, ['confirm', '/usr/bin/pkexec']);
    });

    test(
      'polkit denial or failed installer never retries through sudo',
      () async {
        for (final code in [126, 1]) {
          calls.clear();
          elevation.runPayload = (exe, args, data) async {
            calls.add(exe);
            return ProcessResult(0, code, '', '');
          };
          expect(await elevation.migrateAppImage(payload), isFalse);
          expect(calls, ['confirm', '/usr/bin/pkexec']);
        }
      },
    );

    test(
      'no polkit agent: authenticate with password only then stream binary',
      () async {
        elevation.runPayload = (exe, args, data) async {
          calls.add(exe);
          expect(data, payload.files);
          if (exe == '/usr/bin/pkexec') return ProcessResult(0, 127, '', '');
          expect(args.take(2), ['-n', '--']);
          expect(args.skip(2), payload.arguments);
          return ProcessResult(0, 0, '', '');
        };
        expect(await elevation.migrateAppImage(payload), isTrue);
        expect(calls, [
          'confirm',
          '/usr/bin/pkexec',
          '/usr/bin/sudo -n -v',
          'password validation',
          '/usr/bin/sudo',
        ]);
      },
    );

    test('cancel sudo prompt prevents payload command', () async {
      elevation.runPayload = (exe, args, data) async {
        calls.add(exe);
        return ProcessResult(0, 127, '', '');
      };
      elevation.askPassword = () async => null;
      expect(await elevation.migrateAppImage(payload), isFalse);
      expect(calls, ['confirm', '/usr/bin/pkexec', '/usr/bin/sudo -n -v']);
    });
  });
}
