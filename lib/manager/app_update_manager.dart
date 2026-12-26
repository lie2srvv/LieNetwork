import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/linux_paths.dart';
import 'package:fl_clash/manager/android_staged_update.dart';
import 'package:fl_clash/manager/in_app_update_dialog.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AppUpdateInfo {
  final String version;
  final String downloadUrl;
  final String? releaseNotes;

  const AppUpdateInfo({
    required this.version,
    required this.downloadUrl,
    this.releaseNotes,
  });

  /// Default GitHub release assets per platform
  static String get defaultDownloadUrl {
    if (Platform.isAndroid) {
      return 'https://github.com/lie2srvv/LieNetwork/releases/latest/download/LieNetwork.apk';
    } else if (Platform.isWindows) {
      return 'https://github.com/lie2srvv/LieNetwork/releases/latest/download/LieNetwork.exe';
    } else if (Platform.isLinux) {
      return 'https://github.com/lie2srvv/LieNetwork/releases/latest/download/LieNetwork.AppImage';
    } else {
      return 'https://github.com/lie2srvv/LieNetwork/releases/latest/download/LieNetwork.apk';
    }
  }

  /// Parses platform-specific update info with fallback to legacy flat format
  factory AppUpdateInfo.fromPlatformJson(Map<String, dynamic> json) {
    String platformKey;
    if (Platform.isAndroid) {
      platformKey = 'android';
    } else if (Platform.isWindows) {
      platformKey = 'windows';
    } else if (Platform.isLinux) {
      platformKey = 'linux';
    } else {
      platformKey = 'other';
    }

    final defaultUrl = defaultDownloadUrl;

    // 1. If combined version.json with OS-specific subobjects (android, windows, linux)
    if (json[platformKey] is Map) {
      final pMap = Map<String, dynamic>.from(json[platformKey] as Map);
      final downloadUrl =
          pMap['url'] as String? ??
          (Platform.isWindows
              ? (pMap['windowsUrl'] as String? ?? defaultUrl)
              : Platform.isLinux
              ? (pMap['linuxUrl'] as String? ?? defaultUrl)
              : (pMap['apkUrl'] as String? ?? defaultUrl));
      return AppUpdateInfo(
        version: pMap['version'] as String? ?? '0.0.0',
        downloadUrl: downloadUrl,
        releaseNotes:
            pMap['releaseNotes'] as String? ?? json['releaseNotes'] as String?,
      );
    }

    // If json has other OS sections but missing current platformKey,
    // NEVER fall back to top-level version (it belongs to a different OS)!
    final isCombinedManifest =
        json.containsKey('android') ||
        json.containsKey('windows') ||
        json.containsKey('linux');
    if (isCombinedManifest) {
      return AppUpdateInfo(
        version: '0.0.0',
        downloadUrl: defaultUrl,
        releaseNotes: null,
      );
    }

    // 2. Direct dedicated platform JSON (e.g. version_linux.json or version_windows.json)
    if (Platform.isLinux &&
        json.containsKey('apkUrl') &&
        !json.containsKey('linuxUrl')) {
      return AppUpdateInfo(
        version: '0.0.0',
        downloadUrl: defaultUrl,
        releaseNotes: null,
      );
    }
    if (Platform.isWindows &&
        json.containsKey('apkUrl') &&
        !json.containsKey('windowsUrl')) {
      return AppUpdateInfo(
        version: '0.0.0',
        downloadUrl: defaultUrl,
        releaseNotes: null,
      );
    }

    final directUrl =
        json['url'] as String? ??
        (Platform.isWindows
            ? (json['windowsUrl'] as String? ?? defaultUrl)
            : Platform.isLinux
            ? (json['linuxUrl'] as String? ?? defaultUrl)
            : (json['apkUrl'] as String? ?? defaultUrl));

    return AppUpdateInfo(
      version: json['version'] as String? ?? '0.0.0',
      downloadUrl: directUrl,
      releaseNotes: json['releaseNotes'] as String?,
    );
  }
}

class AppUpdateManager {
  // Primary update manifest in GitHub main branch
  static const String _primaryGitHubVersionUrl =
      'https://raw.githubusercontent.com/lie2srvv/LieNetwork/main/version.json';

  // Fallbacks on personal server
  static const String _fallbackServerVersionUrl =
      'https://clck.lie2srvv.com/files/version.json';

  static String get _platformServerVersionUrl {
    if (Platform.isAndroid) {
      return 'https://clck.lie2srvv.com/files/version_android.json';
    } else if (Platform.isWindows) {
      return 'https://clck.lie2srvv.com/files/version_windows.json';
    } else if (Platform.isLinux) {
      return 'https://clck.lie2srvv.com/files/version_linux.json';
    }
    return _fallbackServerVersionUrl;
  }

  // Fallback update check via GitHub Releases API
  static const String _gitHubReleasesApiUrl =
      'https://api.github.com/repos/lie2srvv/LieNetwork/releases/latest';

  static const String _skippedVersionKey = 'skippedUpdateVersion';
  static const Duration _periodicCheckInterval = Duration(minutes: 1);
  static const Duration _autoCheckThrottle = Duration(minutes: 10);

  static bool isNewerVersion(String latest, String current) {
    final l = latest
        .replaceFirst(RegExp(r'^[vV]'), '')
        .split('.')
        .map((e) => int.tryParse(e) ?? 0)
        .toList();
    final c = current
        .replaceFirst(RegExp(r'^[vV]'), '')
        .split('.')
        .map((e) => int.tryParse(e) ?? 0)
        .toList();

    while (l.length < 3) {
      l.add(0);
    }
    while (c.length < 3) {
      c.add(0);
    }

    for (int i = 0; i < 3; i++) {
      if (l[i] > c[i]) return true;
      if (l[i] < c[i]) return false;
    }
    return false;
  }

  static Future<AppUpdateInfo?> fetchUpdate({
    bool reportUnavailable = false,
  }) async {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 6),
        receiveTimeout: const Duration(seconds: 8),
      ),
    );

    Map<String, dynamic>? parseData(dynamic raw) {
      if (raw == null) return null;
      if (raw is Map<String, dynamic>) return raw;
      if (raw is Map) return Map<String, dynamic>.from(raw);
      if (raw is String) {
        try {
          final decoded = jsonDecode(raw);
          if (decoded is Map) return Map<String, dynamic>.from(decoded);
        } catch (_) {}
      }
      return null;
    }

    final currentVersion = globalState.packageInfo.version;

    // 1. Primary: check latest versions manifest from GitHub raw
    try {
      final cacheBuster = DateTime.now().millisecondsSinceEpoch;
      final response = await dio.get<dynamic>(
        '$_primaryGitHubVersionUrl?t=$cacheBuster',
      );
      if (response.statusCode == 200 && response.data != null) {
        final data = parseData(response.data);
        if (data != null) {
          final updateInfo = AppUpdateInfo.fromPlatformJson(data);
          if (isNewerVersion(updateInfo.version, currentVersion)) {
            return updateInfo;
          }
          return null;
        }
      }
    } catch (_) {}

    // 2. Secondary fallback: check platform-specific manifest on personal server
    try {
      final cacheBuster = DateTime.now().millisecondsSinceEpoch;
      final response = await dio.get<dynamic>(
        '$_platformServerVersionUrl?t=$cacheBuster',
      );
      if (response.statusCode == 200 && response.data != null) {
        final data = parseData(response.data);
        if (data != null) {
          final updateInfo = AppUpdateInfo.fromPlatformJson(data);
          if (isNewerVersion(updateInfo.version, currentVersion)) {
            return updateInfo;
          }
          return null;
        }
      }
    } catch (_) {}

    // 3. Tertiary fallback: check combined version.json on personal server
    try {
      final cacheBuster = DateTime.now().millisecondsSinceEpoch;
      final response = await dio.get<dynamic>(
        '$_fallbackServerVersionUrl?t=$cacheBuster',
      );
      if (response.statusCode == 200 && response.data != null) {
        final data = parseData(response.data);
        if (data != null) {
          final updateInfo = AppUpdateInfo.fromPlatformJson(data);
          if (isNewerVersion(updateInfo.version, currentVersion)) {
            return updateInfo;
          }
          return null;
        }
      }
    } catch (_) {}

    // 4. Final fallback: check official GitHub Releases API
    try {
      final releaseResponse = await dio.get<dynamic>(
        _gitHubReleasesApiUrl,
        options: Options(headers: {'Accept': 'application/vnd.github.v3+json'}),
      );
      if (releaseResponse.statusCode == 200 && releaseResponse.data != null) {
        final rData = parseData(releaseResponse.data);
        if (rData != null) {
          final tagName = (rData['tag_name'] as String? ?? '').replaceFirst(
            RegExp(r'^[vV]'),
            '',
          );
          final body = rData['body'] as String?;
          final cleanedBody = body
              ?.replaceAll(RegExp(r'^#{1,6}\s*', multiLine: true), '')
              .replaceAll('**', '')
              .replaceAll('__', '')
              .replaceAll('`', '')
              .replaceAll(RegExp(r'^\s*-\s+', multiLine: true), '• ')
              .trim();
          if (tagName.isNotEmpty && isNewerVersion(tagName, currentVersion)) {
            return AppUpdateInfo(
              version: tagName,
              downloadUrl: AppUpdateInfo.defaultDownloadUrl,
              releaseNotes: cleanedBody,
            );
          }
          return null;
        }
      }
    } catch (_) {}

    if (reportUnavailable) {
      throw const FormatException('Update sources unavailable');
    }
    return null;
  }

  static Timer? _periodicUpdateTimer;
  static DateTime? _lastAutoCheckAt;
  static String? _lastNotifiedVersion;
  static bool _dialogOpen = false;
  static AndroidStagedUpdate? _android;
  static AppLifecycleListener? _androidLifecycle;
  static Timer? _androidPoll;
  static bool _androidForeground = false;
  static bool _inspectingAndroid = false;
  static bool _androidRecheck = false;
  static AndroidReadyPrompt _readyPrompt = AndroidReadyPrompt();
  static AppUpdateInfo? _knownAndroidUpdate;

  static Future<String?> _getSkippedVersion() async {
    try {
      final sp = await preferences.sharedPreferences;
      return sp?.getString(_skippedVersionKey);
    } catch (_) {
      return null;
    }
  }

  static Future<void> skipVersion(String version) async {
    try {
      final sp = await preferences.sharedPreferences;
      await sp?.setString(_skippedVersionKey, version);
    } catch (_) {}
  }

  static void _attachAndroid() {
    final androidApp = app;
    if (androidApp == null || _android != null) return;
    final update = AndroidStagedUpdate(androidApp.methodChannel);
    _android = update;
    update.addListener(_scheduleAndroidPoll);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _androidForeground =
        lifecycle == null || lifecycle == AppLifecycleState.resumed;
    _androidLifecycle = AppLifecycleListener(
      onStateChange: (state) {
        _androidForeground = state == AppLifecycleState.resumed;
        _scheduleAndroidPoll();
        if (_androidForeground) unawaited(_inspectAndroid());
      },
    );
    androidApp.onUpdaterChanged = () => unawaited(_inspectAndroid());
    unawaited(_inspectAndroid());
  }

  static void dispose() {
    _periodicUpdateTimer?.cancel();
    _periodicUpdateTimer = null;
    _androidPoll?.cancel();
    _androidPoll = null;
    _androidLifecycle?.dispose();
    _androidLifecycle = null;
    if (_android != null) app?.onUpdaterChanged = null;
    _android?.dispose();
    _android = null;
    _androidForeground = false;
    _readyPrompt = AndroidReadyPrompt();
    _knownAndroidUpdate = null;
    _lastNotifiedVersion = null;
    _lastAutoCheckAt = null;
  }

  static void _scheduleAndroidPoll() {
    if (!_androidForeground ||
        _android?.value.phase != AndroidUpdatePhase.downloading) {
      _androidPoll?.cancel();
      _androidPoll = null;
      return;
    }
    _androidPoll ??= Timer.periodic(
      const Duration(seconds: 1),
      (_) => unawaited(_inspectAndroid()),
    );
  }

  static AppUpdateInfo _androidInfo(String version) {
    final known = _knownAndroidUpdate;
    return known != null && known.version == version
        ? known
        : AppUpdateInfo(
            version: version,
            downloadUrl: AppUpdateInfo.defaultDownloadUrl,
          );
  }

  static Future<void> _inspectAndroid() async {
    final updater = _android;
    if (!_androidForeground || updater == null) return;
    if (_inspectingAndroid) {
      _androidRecheck = true;
      return;
    }
    _inspectingAndroid = true;
    try {
      await updater.refresh();
      final state = updater.value;
      final version = state.version;
      if (_android != updater ||
          !_androidForeground ||
          state.phase != AndroidUpdatePhase.ready ||
          version == null ||
          !isNewerVersion(version, globalState.packageInfo.version)) {
        return;
      }
      final tapped = await updater.consumeNotificationTap();
      final skipped = await _getSkippedVersion();
      final context = globalState.navigatorKey.currentContext;
      if (_android != updater ||
          !_androidForeground ||
          _dialogOpen ||
          context == null ||
          !context.mounted) {
        return;
      }
      if (_readyPrompt.take(
        version: version,
        notificationTap: tapped,
        skippedVersion: skipped,
      )) {
        showUpdateDialog(context, _androidInfo(version));
      }
    } finally {
      _inspectingAndroid = false;
      if (_androidRecheck) {
        _androidRecheck = false;
        unawaited(_inspectAndroid());
      }
    }
  }

  /// Automatically triggered on application startup and every minute
  static Future<void> autoCheckUpdate(WidgetRef ref) async {
    _attachAndroid();
    final autoCheck = ref.read(appSettingProvider).autoCheckUpdate;
    if (!autoCheck) {
      _periodicUpdateTimer?.cancel();
      _periodicUpdateTimer = null;
      return;
    }

    // Wait 3 seconds after startup to not compete with network initialization
    await Future<void>.delayed(const Duration(seconds: 3));
    if (!ref.context.mounted || !ref.read(appSettingProvider).autoCheckUpdate) {
      return;
    }
    _lastAutoCheckAt = DateTime.now();
    await _checkAndNotifyUpdate(ref);
    if (!ref.context.mounted) return;

    // Start periodic check; settings and throttle are checked on each tick
    _periodicUpdateTimer?.cancel();
    _periodicUpdateTimer = Timer.periodic(_periodicCheckInterval, (_) async {
      if (!ref.context.mounted || (_android != null && !_androidForeground)) {
        return;
      }
      final autoCheckEnabled = ref.read(appSettingProvider).autoCheckUpdate;
      if (!autoCheckEnabled) return;
      final now = DateTime.now();
      final last = _lastAutoCheckAt;
      if (last != null && now.difference(last) < _autoCheckThrottle) {
        return;
      }
      _lastAutoCheckAt = now;
      await _checkAndNotifyUpdate(ref);
    });
  }

  static Future<void> _checkAndNotifyUpdate(WidgetRef ref) async {
    final android = _android;
    if (android != null) {
      if (!_androidForeground) return;
      await _inspectAndroid();
      if (android.value.busy || _dialogOpen) return;
    }
    final update = await fetchUpdate();
    if (update == null || (android != null && _android != android)) return;
    final stagedVersion = android?.value.version;
    if (stagedVersion != null &&
        android?.value.phase == AndroidUpdatePhase.ready &&
        !isNewerVersion(update.version, stagedVersion)) {
      return;
    }
    if (android != null && (_dialogOpen || android.value.busy)) return;
    final alreadyNotified = _lastNotifiedVersion == update.version;
    final retryMetadata =
        android?.value.canRetryMetadata(update.version) ?? false;
    if (alreadyNotified && !retryMetadata) return;
    final skipped = await _getSkippedVersion();
    if (skipped == update.version ||
        !ref.context.mounted ||
        !ref.read(appSettingProvider).autoCheckUpdate ||
        (android != null && !_androidForeground)) {
      return;
    }
    _lastNotifiedVersion = update.version;
    final loc = currentAppLocalizations;

    if (android != null) {
      _knownAndroidUpdate = update;
      await android.start(
        version: update.version,
        notificationTitle: loc.updateReady,
        notificationAction: loc.updateNow,
        retry: retryMetadata,
      );
      if (_android != android || !_androidForeground) return;
      if (android.value.phase == AndroidUpdatePhase.ready) {
        unawaited(_inspectAndroid());
        return;
      }
      if (android.value.phase == AndroidUpdatePhase.downloading) return;
    }

    if (alreadyNotified) return;
    dialogs.showBanner(
      loc.newVersionAvailable(update.version),
      level: BannerLevel.info,
      onTap: () {
        final activeContext = globalState.navigatorKey.currentContext;
        if (activeContext != null && activeContext.mounted) {
          showUpdateDialog(activeContext, update);
        }
      },
    );
  }

  /// Manually triggered from Tools -> Other -> Check Updates
  static Future<void> manualCheckUpdate(BuildContext context) async {
    _attachAndroid();
    final android = _android;
    String? retryVersion;
    if (android != null) {
      await android.refresh();
      if (!context.mounted) return;
      final state = android.value;
      final version = state.version;
      if (version != null &&
          isNewerVersion(version, globalState.packageInfo.version)) {
        if (state.busy || state.phase == AndroidUpdatePhase.ready) {
          if (state.phase == AndroidUpdatePhase.ready) {
            _readyPrompt.markShown(version);
          }
          showUpdateDialog(context, _androidInfo(version));
          return;
        }
        retryVersion = version;
      }
    }
    final loc = context.appLocalizations;
    dialogs.showBanner(loc.statusChecking, level: BannerLevel.info);

    try {
      final update = await fetchUpdate(reportUnavailable: android != null);
      if (!context.mounted) return;
      final currentLoc = context.appLocalizations;

      if (update != null) {
        if (android != null) _knownAndroidUpdate = update;
        showUpdateDialog(context, update);
      } else if (retryVersion != null) {
        showUpdateDialog(context, _androidInfo(retryVersion));
      } else {
        dialogs.showBanner(
          currentLoc.latestVersionInstalled,
          level: BannerLevel.success,
        );
      }
    } catch (_) {
      if (!context.mounted) return;
      if (retryVersion != null) {
        showUpdateDialog(context, _androidInfo(retryVersion));
        return;
      }
      dialogs.showBanner(
        context.appLocalizations.updateCheckError,
        level: BannerLevel.error,
      );
    }
  }

  static void showUpdateDialog(BuildContext context, AppUpdateInfo update) {
    if (_dialogOpen) return;
    _dialogOpen = true;
    final container = ProviderScope.containerOf(context, listen: false);
    unawaited(
      dialogs
          .showCommonDialog<void>(
            child: InAppUpdateDialog(
              updateInfo: update,
              archPackage: isArchPackageBinary(
                linux: Platform.isLinux,
                executable: Platform.resolvedExecutable,
              ),
              androidUpdate: _android,
              onExitForUpdate: () =>
                  container.read(systemActionProvider.notifier).handleExit(),
              onLater: () {
                unawaited(skipVersion(update.version));
              },
            ),
          )
          .whenComplete(() {
            _dialogOpen = false;
          }),
    );
  }
}
