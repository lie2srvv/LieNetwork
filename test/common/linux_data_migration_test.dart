import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../helpers/app_paths.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  late Directory legacy;
  late Directory target;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('linux_data_migration');
    legacy = Directory(p.join(temp.path, 'com.lie2srvv.vpn'))..createSync();
    target = Directory(p.join(temp.path, 'com.lie2srvv.network'));
  });

  tearDown(() {
    if (temp.existsSync()) {
      temp.deleteSync(recursive: true);
    }
  });

  test('copies legacy Linux data including streak and preferences', () async {
    File(p.join(legacy.path, 'config.yaml')).writeAsStringSync('mode: rule\n');
    File(
      p.join(legacy.path, 'shared_preferences.json'),
    ).writeAsStringSync('{"flutter.lie_sec_ds":"salt"}');
    File(
      p.join(legacy.path, 'streak_secure.dat'),
    ).writeAsStringSync('c2lnbmVk');
    Directory(p.join(legacy.path, 'profiles')).createSync();
    File(
      p.join(legacy.path, 'profiles', '1.yaml'),
    ).writeAsStringSync('proxies: []\n');
    File(p.join(legacy.path, 'FlClash.lock')).writeAsStringSync('');

    await useAppPaths(target);
    final migrated = await appPath.homeDirPath;
    expect(migrated, target.path);
    expect(File(p.join(migrated, 'streak_secure.dat')).existsSync(), isTrue);
    expect(
      File(p.join(migrated, 'shared_preferences.json')).existsSync(),
      isTrue,
    );
    expect(File(p.join(migrated, 'profiles', '1.yaml')).existsSync(), isTrue);
    expect(File(p.join(migrated, 'FlClash.lock')).existsSync(), isFalse);
  }, skip: !Platform.isLinux);

  test('does not overwrite existing target data', () async {
    File(p.join(legacy.path, 'streak_secure.dat')).writeAsStringSync('old');
    target.createSync();
    File(p.join(target.path, 'config.yaml')).writeAsStringSync('new\n');
    File(p.join(target.path, 'streak_secure.dat')).writeAsStringSync('new');

    await useAppPaths(target);
    final migrated = await appPath.homeDirPath;
    expect(migrated, target.path);
    expect(File(p.join(migrated, 'config.yaml')).readAsStringSync(), 'new\n');
    expect(
      File(p.join(migrated, 'streak_secure.dat')).readAsStringSync(),
      'new',
    );
  }, skip: !Platform.isLinux);
}
