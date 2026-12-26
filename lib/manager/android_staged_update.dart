import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum AndroidUpdatePhase { idle, preparing, downloading, ready, error }

typedef AndroidUpdateAsset = ({String name, String sha256});

final _releaseVersion = RegExp(r'^\d{1,6}\.\d{1,6}\.\d{1,6}$');
final _checksumLine = RegExp(r'^([0-9a-fA-F]{64}) [ *](.+)$');
const _officialAbis = {'arm64-v8a', 'armeabi-v7a', 'x86_64'};
const _checksumLimit = 32 * 1024;

bool _validVersion(String value) =>
    _releaseVersion.firstMatch(value)?.end == value.length;

Uri? androidUpdateChecksumsUri(String version) {
  if (!_validVersion(version)) return null;
  return Uri.https(
    'github.com',
    '/lie2srvv/LieNetwork/releases/download/v$version/LieNetwork-$version-SHA256SUMS',
  );
}

AndroidUpdateAsset? selectAndroidUpdateAsset(
  String version,
  Iterable<String> abis,
  String checksums,
) {
  if (!_validVersion(version) || checksums.length > _checksumLimit) {
    return null;
  }
  final names = [
    for (final abi in abis)
      if (_officialAbis.contains(abi)) 'LieNetwork-$version-android-$abi.apk',
    'LieNetwork.apk',
  ];
  final byName = <String, String>{};
  for (final line in const LineSplitter().convert(checksums)) {
    final match = _checksumLine.firstMatch(line.trim());
    if (match == null || !names.contains(match[2])) continue;
    final name = match[2]!;
    final digest = match[1]!.toLowerCase();
    if (byName.putIfAbsent(name, () => digest) != digest) return null;
  }
  for (final name in names) {
    if (byName[name] case final digest?) return (name: name, sha256: digest);
  }
  return null;
}

final class AndroidUpdateState {
  const AndroidUpdateState(
    this.phase, {
    this.version,
    this.received = 0,
    this.total = 0,
    this.error,
  });

  factory AndroidUpdateState.fromPlatform(Map<String, Object?>? data) {
    final version = data?['version'];
    if (version is! String || !_validVersion(version)) {
      return idle;
    }
    return switch (data?['state']) {
      'downloading' => AndroidUpdateState(
        AndroidUpdatePhase.downloading,
        version: version,
        received: data?['received'] is int ? data!['received'] as int : 0,
        total: data?['total'] is int ? data!['total'] as int : 0,
      ),
      'ready' => AndroidUpdateState(AndroidUpdatePhase.ready, version: version),
      'error' => AndroidUpdateState(
        AndroidUpdatePhase.error,
        version: version,
        error: data?['error'] is String ? data!['error'] as String : null,
      ),
      _ => idle,
    };
  }

  static const idle = AndroidUpdateState(AndroidUpdatePhase.idle);

  final AndroidUpdatePhase phase;
  final String? version;
  final int received;
  final int total;
  final String? error;

  bool get busy =>
      phase == AndroidUpdatePhase.preparing ||
      phase == AndroidUpdatePhase.downloading;

  bool canRetryMetadata(String release) =>
      phase == AndroidUpdatePhase.error &&
      version == release &&
      error == 'metadataUnavailable';

  @override
  bool operator ==(Object other) =>
      other is AndroidUpdateState &&
      (phase, version, received, total, error) ==
          (
            other.phase,
            other.version,
            other.received,
            other.total,
            other.error,
          );

  @override
  int get hashCode => Object.hash(phase, version, received, total, error);
}

final class AndroidReadyPrompt {
  String? _shownVersion;

  void markShown(String version) => _shownVersion = version;

  bool take({
    required String version,
    required bool notificationTap,
    required String? skippedVersion,
  }) {
    if (!notificationTap &&
        (_shownVersion == version || skippedVersion == version)) {
      return false;
    }
    markShown(version);
    return true;
  }
}

final class AndroidStagedUpdate extends ValueNotifier<AndroidUpdateState> {
  AndroidStagedUpdate(
    this._channel, {
    Future<String> Function(Uri)? readChecksums,
  }) : _readChecksums = readChecksums ?? _fetchChecksums,
       super(AndroidUpdateState.idle);

  final MethodChannel _channel;
  final Future<String> Function(Uri) _readChecksums;
  int _revision = 0;
  bool _preparing = false;
  bool _disposed = false;

  Future<void> start({
    required String version,
    required String notificationTitle,
    required String notificationAction,
    bool retry = false,
  }) async {
    if (_preparing || _disposed) return;
    if (value.version == version &&
        (value.busy || value.phase == AndroidUpdatePhase.ready)) {
      return;
    }
    _preparing = true;
    final revision = ++_revision;
    value = AndroidUpdateState(AndroidUpdatePhase.preparing, version: version);
    var error = 'download';
    try {
      final uri = androidUpdateChecksumsUri(version);
      if (uri == null) {
        error = 'invalid';
        return;
      }
      final abis =
          await _channel.invokeListMethod<String>('updaterAbis') ?? const [];
      final sums = await _readChecksums(uri);
      final asset = selectAndroidUpdateAsset(version, abis, sums);
      if (asset == null) {
        error = 'checksum';
        return;
      }
      if (_disposed) return;
      final data = await _channel
          .invokeMapMethod<String, Object?>('updaterStart', {
            'version': version,
            'name': asset.name,
            'sha256': asset.sha256,
            'title': notificationTitle,
            'action': notificationAction,
            'retry': retry,
          });
      _apply(revision, AndroidUpdateState.fromPlatform(data));
    } on DioException catch (failure) {
      final status = failure.response?.statusCode;
      error = switch (status) {
        404 => 'missing',
        final int code when code == 429 || code >= 500 => 'metadataUnavailable',
        null
            when const {
              DioExceptionType.connectionTimeout,
              DioExceptionType.sendTimeout,
              DioExceptionType.receiveTimeout,
              DioExceptionType.connectionError,
            }.contains(failure.type) =>
          'metadataUnavailable',
        _ => 'download',
      };
    } on PlatformException {
      error = 'failed';
    } on MissingPluginException {
      error = 'failed';
    } finally {
      _preparing = false;
      if (!_disposed &&
          _revision == revision &&
          (value.phase == AndroidUpdatePhase.preparing ||
              value.phase == AndroidUpdatePhase.idle)) {
        value = AndroidUpdateState(
          AndroidUpdatePhase.error,
          version: version,
          error: error,
        );
      }
    }
  }

  Future<void> refresh() async {
    if (_preparing || _disposed) return;
    final revision = _revision;
    try {
      final data = await _channel.invokeMapMethod<String, Object?>(
        'updaterState',
      );
      final next = AndroidUpdateState.fromPlatform(data);
      if (next.phase == AndroidUpdatePhase.idle &&
          value.phase == AndroidUpdatePhase.error) {
        return;
      }
      _apply(revision, next);
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }

  void _apply(int revision, AndroidUpdateState next) {
    if (!_disposed && revision == _revision) value = next;
  }

  Future<bool> consumeNotificationTap() async {
    try {
      return await _channel.invokeMethod<bool>('updaterConsumeTap') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<String> install(String version) async {
    if (value.phase != AndroidUpdatePhase.ready || value.version != version) {
      return 'notReady';
    }
    try {
      return await _channel.invokeMethod<String>('updaterInstall', {
            'version': version,
          }) ??
          'failed';
    } on PlatformException {
      return 'failed';
    } on MissingPluginException {
      return 'failed';
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  static Future<String> _fetchChecksums(Uri uri) async {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 12),
      ),
    );
    final token = CancelToken();
    try {
      final response = await dio.getUri<String>(
        uri,
        options: Options(responseType: ResponseType.plain, maxRedirects: 3),
        cancelToken: token,
        onReceiveProgress: (received, total) {
          if (received > _checksumLimit || total > _checksumLimit) {
            token.cancel();
          }
        },
      );
      return response.data ?? '';
    } finally {
      dio.close();
    }
  }
}
