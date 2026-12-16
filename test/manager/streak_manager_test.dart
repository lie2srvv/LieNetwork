import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:fl_clash/manager/streak_manager.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_paths.dart';
import '../helpers/preferences.dart';

String _dateMsk(DateTime time) {
  final d = time.toUtc().add(const Duration(hours: 3));
  final y = d.year.toString().padLeft(4, '0');
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '$y-$m-$day';
}

String _signature(Map<String, dynamic> data, String salt) {
  final payload =
      '${data['count']}|${data['lastActiveDateMsk']}|'
      '${data['restoresUsedThisMonth']}|${data['currentMonthMsk']}|$salt';
  return Hmac(
    sha256,
    utf8.encode('LieVPN_Flame_Streak_Secret_2026_@#!'),
  ).convert(utf8.encode(payload)).toString();
}

String _signedRaw(Map<String, dynamic> data, {required String salt}) {
  final sig = _signature(data, salt);
  return base64.encode(utf8.encode(json.encode({...data, 'sig': sig})));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('connecting before init keeps the verified backup streak', () async {
    final root = await Directory.systemTemp.createTemp('streak_manager_test_');
    addTearDown(() => root.delete(recursive: true));
    final today = _dateMsk(DateTime.now());
    final yesterday = _dateMsk(
      DateTime.now().subtract(const Duration(days: 1)),
    );
    const salt = 'test-device-salt';
    final backup = _signedRaw({
      'count': 5,
      'lastActiveDateMsk': yesterday,
      'lastCheckDateMsk': yesterday,
      'restoresUsedThisMonth': 0,
      'currentMonthMsk': today.substring(0, 7),
      'lastMilestoneDismissed': 0,
    }, salt: salt);

    await useAppPaths(root);
    File('${root.path}/streak_secure.dat').writeAsStringSync('corrupted');
    await mockPreferences({'lie_sec_ds': salt, 'lie_streak_backup': backup});

    final manager = StreakManager.instance;
    addTearDown(manager.dispose);
    await manager.onSuccessfulConnection();

    expect(manager.streakNotifier.value.count, 6);
    expect(manager.streakNotifier.value.isActiveToday, isTrue);
    expect(manager.streakNotifier.value.lastActiveDateMsk, today);

    final saved =
        json.decode(
              utf8.decode(
                base64.decode(
                  File('${root.path}/streak_secure.dat').readAsStringSync(),
                ),
              ),
            )
            as Map<String, dynamic>;
    expect(saved['count'], 6);
    expect(saved['lastActiveDateMsk'], today);
    final savedSig = saved.remove('sig') as String;
    expect(savedSig, _signature(saved, salt));
  });

  test('yesterday active streak does not offer restore', () {
    final state = StreakState.fromJson({
      'count': 5,
      'lastActiveDateMsk': '2026-12-16',
    }, todayMsk: '2026-12-17');
    expect(state.isActiveToday, isFalse);
    expect(state.canRestore, isFalse);

    final broken = StreakState.fromJson({
      'count': 5,
      'lastActiveDateMsk': '2026-12-15',
    }, todayMsk: '2026-12-17');
    expect(broken.canRestore, isTrue);
  });
}
