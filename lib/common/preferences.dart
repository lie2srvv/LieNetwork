import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/boot_record.dart';
import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/future.dart';
import 'package:fl_clash/common/print.dart';
import 'package:fl_clash/common/string.dart';
import 'package:fl_clash/common/system_dns.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppliedConfigKind { none, emptyFallback, valid }

@immutable
class AppliedConfigMark {
  final AppliedConfigKind kind;
  final String? md5;

  const AppliedConfigMark.none() : kind = AppliedConfigKind.none, md5 = null;

  const AppliedConfigMark.emptyFallback()
    : kind = AppliedConfigKind.emptyFallback,
      md5 = null;

  const AppliedConfigMark.valid(String this.md5)
    : assert(md5 != ''),
      kind = AppliedConfigKind.valid;

  factory AppliedConfigMark.fromStored(String? raw) => switch (raw) {
    null => const AppliedConfigMark.none(),
    '' => const AppliedConfigMark.emptyFallback(),
    final md5 => AppliedConfigMark.valid(md5),
  };

  bool get isEmptyFallback => kind == AppliedConfigKind.emptyFallback;

  @override
  bool operator ==(Object other) =>
      other is AppliedConfigMark && other.kind == kind && other.md5 == md5;

  @override
  int get hashCode => Object.hash(kind, md5);

  @override
  String toString() => switch (kind) {
    AppliedConfigKind.none => 'AppliedConfigMark.none()',
    AppliedConfigKind.emptyFallback => 'AppliedConfigMark.emptyFallback()',
    AppliedConfigKind.valid => 'AppliedConfigMark.valid($md5)',
  };
}

class Preferences {
  static Preferences? _instance;
  var _store = ResolveOnce(_open);

  Future<bool> get isInit async => await _store.value != null;

  Preferences._internal();

  static Future<SharedPreferences?> _open() async {
    try {
      return await SharedPreferences.getInstance();
    } catch (_) {
      return null;
    }
  }

  @visibleForTesting
  Future<void> rebind() async {
    _store = ResolveOnce(_open);
    await _store.value;
  }

  factory Preferences() {
    _instance ??= Preferences._internal();
    return _instance!;
  }

  Future<int> getVersion() async {
    final preferences = await _store.value;
    return preferences?.getInt('version') ?? 0;
  }

  Future<void> setVersion(int version) async {
    final preferences = await _store.value;
    await preferences?.setInt('version', version);
  }

  Future<int> getUpgradeVersion() async {
    final preferences = await _store.value;
    return preferences?.getInt('upgradeVersion') ?? 0;
  }

  Future<void> setUpgradeVersion(int version) async {
    final preferences = await _store.value;
    await preferences?.setInt('upgradeVersion', version);
  }

  Future<void> saveShareState(SharedState shareState) async {
    final preferences = await _store.value;
    await preferences?.setString('sharedState', json.encode(shareState));
  }

  /// The state of the config.yaml the Core last accepted, which is also what
  /// the Android service applies when it starts without Flutter.
  Future<AppliedConfigMark> getAppliedConfigMark() async {
    final preferences = await _store.value;
    return AppliedConfigMark.fromStored(
      preferences?.getString(appliedConfigMd5Key),
    );
  }

  Future<void> saveAppliedConfigMark(AppliedConfigMark mark) async {
    final preferences = await _store.value;
    final raw = switch (mark.kind) {
      AppliedConfigKind.none => null,
      AppliedConfigKind.emptyFallback => '',
      AppliedConfigKind.valid => mark.md5,
    };
    final saved = raw == null
        ? await preferences?.remove(appliedConfigMd5Key)
        : await preferences?.setString(appliedConfigMd5Key, raw);
    if (saved == false) {
      throw StateError('Could not save the applied config mark');
    }
  }

  /// Stored apart from the config, so a backup never carries it and a
  /// restored install makes its own.
  Future<String> getHostCredential() async {
    final preferences = await _store.value;
    final stored = preferences?.getString(hostCredentialKey);
    if (stored != null && stored.isNotEmpty) {
      return stored;
    }
    final created = '${generateRandomSecret(16)}:${generateRandomSecret(32)}';
    await preferences?.setString(hostCredentialKey, created);
    return created;
  }

  Future<Map<String, Object?>?> getConfigMap() async {
    try {
      final preferences = await _store.value;
      final configString = preferences?.getString(configKey);
      if (configString == null) return null;
      final Map<String, Object?>? configMap = json.decode(configString);
      return configMap;
    } catch (e) {
      commonPrint.log(
        'getConfigMap error ${e.toString()}',
        logLevel: LogLevel.warning,
      );
      return null;
    }
  }

  Future<Map<String, Object?>?> getClashConfigMap() async {
    try {
      final preferences = await _store.value;
      final clashConfigString = preferences?.getString(clashConfigKey);
      if (clashConfigString == null) return null;
      return json.decode(clashConfigString);
    } catch (e) {
      commonPrint.log(
        'getClashConfigMap error ${e.toString()}',
        logLevel: LogLevel.warning,
      );
      return null;
    }
  }

  Future<void> clearClashConfig() async {
    try {
      final preferences = await _store.value;
      await preferences?.remove(clashConfigKey);
      return;
    } catch (e) {
      commonPrint.log(
        'clearClashConfig error ${e.toString()}',
        logLevel: LogLevel.warning,
      );
      return;
    }
  }

  Future<bool> saveConfig(Config config) async {
    final preferences = await _store.value;
    return preferences?.setString(configKey, json.encode(config)) ?? false;
  }

  Future<SystemDnsRecord?> getSystemDnsRecord() async {
    try {
      final sharedPreferencesIns = await _store.value;
      final raw = sharedPreferencesIns?.getString(systemDnsRecordKey);
      if (raw == null) {
        return null;
      }
      return SystemDnsRecord.fromJson(json.decode(raw));
    } catch (e) {
      commonPrint.log(
        'getSystemDnsRecord error ${e.toString()}',
        logLevel: LogLevel.warning,
      );
      return null;
    }
  }

  Future<void> clearSystemDnsRecord() async {
    final sharedPreferencesIns = await _store.value;
    await sharedPreferencesIns?.remove(systemDnsRecordKey);
  }

  Future<BootRecord?> getBootRecord() async {
    try {
      final sharedPreferencesIns = await _store.value;
      final raw = sharedPreferencesIns?.getString(bootRecordKey);
      if (raw == null) {
        return null;
      }
      return BootRecord.fromJson(json.decode(raw));
    } catch (e) {
      commonPrint.log(
        'getBootRecord error ${e.toString()}',
        logLevel: LogLevel.warning,
      );
      return null;
    }
  }

  Future<void> saveBootRecord(BootRecord record) async {
    final sharedPreferencesIns = await _store.value;
    await sharedPreferencesIns?.setString(bootRecordKey, json.encode(record));
  }

  /// SharedPreferences instance once the store has opened (compat for fork managers).
  Future<SharedPreferences?> get sharedPreferences => _store.value;

  Future<String?> getSubNotifyStage(int profileId) async {
    final sp = await _store.value;
    return sp?.getString('sub_notify_stage_$profileId');
  }

  Future<void> saveSubNotifyStage(int profileId, String stage) async {
    final sp = await _store.value;
    await sp?.setString('sub_notify_stage_$profileId', stage);
  }

  Future<void> clearSubNotifyStage(int profileId) async {
    final sp = await _store.value;
    await sp?.remove('sub_notify_stage_$profileId');
  }

  Future<Map<String, dynamic>?> getPendingPayment() async {
    final sp = await _store.value;
    final str = sp?.getString('liepay_pending_payment');
    if (str == null) return null;
    try {
      return json.decode(str) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<void> savePendingPayment({
    required String orderId,
    required String clientSecret,
    required String username,
    bool isRenewal = false,
  }) async {
    final sp = await _store.value;
    final data = {
      'order_id': orderId,
      'client_secret': clientSecret,
      'username': username,
      'is_renewal': isRenewal,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    };
    await sp?.setString('liepay_pending_payment', json.encode(data));
  }

  Future<void> clearPendingPayment() async {
    final sp = await _store.value;
    await sp?.remove('liepay_pending_payment');
  }

  Future<bool> getCommissionWarningDismissed() async {
    final sp = await _store.value;
    return sp?.getBool('liepay_commission_warning_dismissed') ?? false;
  }

  Future<void> saveCommissionWarningDismissed(bool value) async {
    final sp = await _store.value;
    await sp?.setBool('liepay_commission_warning_dismissed', value);
  }

  Future<void> clearPreferences() async {
    final sharedPreferencesIns = await _store.value;
    await sharedPreferencesIns?.clear();
  }
}

final preferences = Preferences();
