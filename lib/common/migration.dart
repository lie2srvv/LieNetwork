import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart';

import 'preferences.dart';
import 'task.dart';

typedef MigrationTransform =
    Future<MigrationData> Function(Map<String, Object?> configMap);

abstract interface class MigrationStore {
  /// False when the backing store could not be opened at all, as opposed to a
  /// store that opened but holds nothing.
  Future<bool> get isAvailable;

  Future<Map<String, Object?>?> getConfigMap();

  Future<int> getVersion();

  Future<Map<String, Object?>?> getClashConfigMap();

  Future<void> restore(MigrationData data);

  Future<bool> saveConfig(Config config);

  Future<void> clearClashConfig();

  Future<void> setVersion(int version);
}

class _AppMigrationStore implements MigrationStore {
  const _AppMigrationStore();

  @override
  Future<bool> get isAvailable => preferences.isInit;

  @override
  Future<Map<String, Object?>?> getConfigMap() => preferences.getConfigMap();

  @override
  Future<int> getVersion() => preferences.getVersion();

  @override
  Future<Map<String, Object?>?> getClashConfigMap() =>
      preferences.getClashConfigMap();

  @override
  Future<void> restore(MigrationData data) {
    return database.restore(
      data.profiles,
      data.scripts,
      data.rules,
      data.links,
      data.proxyGroups,
    );
  }

  @override
  Future<bool> saveConfig(Config config) => preferences.saveConfig(config);

  @override
  Future<void> clearClashConfig() => preferences.clearClashConfig();

  @override
  Future<void> setVersion(int version) => preferences.setVersion(version);
}

class Migration {
  final MigrationStore _store;
  final MigrationTransform _migrateV0;

  Migration({required MigrationStore store, MigrationTransform? migrateV0})
    : _store = store,
      _migrateV0 = migrateV0 ?? oldToNowTask;

  static const currentVersion = 1;

  Future<Config> run() async {
    final configMap = await _store.getConfigMap();
    var oldVersion = await _store.getVersion();
    Config? config;
    if (oldVersion > currentVersion) {
      throw StateError(
        'Local data version $oldVersion is newer than $currentVersion.',
      );
    }
    if (oldVersion == currentVersion) {
      try {
        config = Config.realFromJson(configMap);
      } catch (_) {
        if (!_isV0(configMap)) {
          throw StateError(
            'Local data is damaged. A reset is required to fix this issue.',
          );
        }
        oldVersion = 0;
      }
      if (config != null) {
        final storedDavPassword = _getStoredDavPassword(configMap);
        final hasPlainTextDavPassword =
            storedDavPassword != null &&
            storedDavPassword == config.davProps?.password;
        if (hasPlainTextDavPassword && !await _store.saveConfig(config)) {
          throw StateError('Failed to obfuscate the legacy WebDAV password');
        }
        return _fixFormerDefaultHostsAndSave(config);
      }
    }

    MigrationData data = MigrationData(configMap: configMap);
    var shouldClearClashConfig = false;
    if (oldVersion == 0) {
      final clashConfigMap = await _store.getClashConfigMap();
      if (_isV0(configMap) && configMap != null) {
        final legacyConfigMap = Map<String, Object?>.from(configMap);
        if (clashConfigMap != null) {
          legacyConfigMap['patchClashConfig'] = clashConfigMap;
          shouldClearClashConfig = true;
        }
        data = await _migrateV0(legacyConfigMap);
      } else if (clashConfigMap != null) {
        final currentConfigMap = Map<String, Object?>.from(
          configMap ?? const {},
        );
        currentConfigMap.putIfAbsent('patchClashConfig', () => clashConfigMap);
        data = MigrationData(configMap: currentConfigMap);
        shouldClearClashConfig = true;
      }
    }

    config = Config.realFromJson(data.configMap);
    await _store.restore(data);
    if (!await _store.saveConfig(config)) {
      // An unopenable store is reported later by the corrupt-cache dialog,
      // which offers a reset; failing here would hide that path.
      if (await _store.isAvailable) {
        throw StateError('Failed to save migrated preferences');
      }
      return config;
    }
    if (shouldClearClashConfig) {
      await _store.clearClashConfig();
    }
    await _store.setVersion(currentVersion);
    return _fixFormerDefaultHostsAndSave(config);
  }

  Future<Config> _fixFormerDefaultHostsAndSave(Config config) async {
    final fixed = _fixFormerDefaultHosts(config);
    if (fixed == config) {
      return config;
    }
    await _store.saveConfig(fixed);
    return fixed;
  }
}

const _formerBypassDefault = '172.2*';
final _bypassDefaultReplacements = [for (var i = 0; i < 10; i++) '172.2$i.*'];
const _formerFakeIpFilterDefault = ['*.lan', 'localhost.ptlogin2.qq.com'];
const _ncsiFakeIpHosts = [
  'dns.msftncsi.com',
  'www.msftncsi.com',
  'www.msftconnecttest.com',
];
const _formerFakeIpHostTypos = {
  'dns.msftnsci.com': ['dns.msftncsi.com'],
  'www.msftnsci.com': ['www.msftncsi.com'],
};

Config _fixFormerDefaultHosts(Config config) {
  final bypassDomain = _replacing(config.networkProps.bypassDomain, {
    _formerBypassDefault: _bypassDefaultReplacements,
  });
  final dns = config.patchClashConfig.dns;
  var fakeIpFilter = _replacing(dns.fakeIpFilter, _formerFakeIpHostTypos);
  if (listEquals(fakeIpFilter, _formerFakeIpFilterDefault)) {
    fakeIpFilter = [
      ...fakeIpFilter,
      ..._ncsiFakeIpHosts.where((host) => !fakeIpFilter.contains(host)),
    ];
  }
  if (listEquals(bypassDomain, config.networkProps.bypassDomain) &&
      listEquals(fakeIpFilter, dns.fakeIpFilter)) {
    return config;
  }
  return config.copyWith(
    networkProps: config.networkProps.copyWith(bypassDomain: bypassDomain),
    patchClashConfig: config.patchClashConfig.copyWith(
      dns: dns.copyWith(fakeIpFilter: fakeIpFilter),
    ),
  );
}

List<String> _replacing(List<String> hosts, Map<String, List<String>> former) {
  if (!hosts.any(former.containsKey)) {
    return hosts;
  }
  final added = <String>{};
  return [
    for (final host in hosts)
      ...switch (former[host]) {
        null => [host],
        final replacements => [
          for (final replacement in replacements)
            if (!hosts.contains(replacement) && added.add(replacement))
              replacement,
        ],
      },
  ];
}

bool _isV0(Map<String, Object?>? configMap) =>
    configMap?['proxiesStyle'] != null;

String? _getStoredDavPassword(Map<String, Object?>? configMap) {
  final dav = configMap?['davProps'] ?? configMap?['dav'];
  if (dav is! Map) {
    return null;
  }
  final password = dav['password'];
  return password is String && password.isNotEmpty ? password : null;
}

final migration = Migration(store: const _AppMigrationStore());
