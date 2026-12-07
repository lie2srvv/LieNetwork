import 'streak_manager.dart';
import 'dart:async';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ConnectionHealthManager extends ConsumerStatefulWidget {
  final Widget child;

  const ConnectionHealthManager({super.key, required this.child});

  @override
  ConsumerState<ConnectionHealthManager> createState() =>
      _ConnectionHealthManagerState();
}

class _ConnectionHealthManagerState
    extends ConsumerState<ConnectionHealthManager> {
  Timer? _healthTimer;
  Timer? _serverChangeTimer;
  bool _isChecking = false;
  bool _pendingCheck = false;
  DateTime? _connectedAt;
  String _lastProxyName = '';
  final List<int> _pingSamples = [];
  int _consecutiveFailures = 0;

  @override
  void initState() {
    super.initState();
    ref.listenManual(isStartProvider, (prev, next) {
      if (next) {
        _connectedAt = DateTime.now();
        _lastProxyName = _resolveProxyName();
        _startHealthTimer();
      } else {
        _stopHealthTimer();
        _serverChangeTimer?.cancel();
        _connectedAt = null;
        _lastProxyName = '';
        _clearPing();
      }
    });

    ref.listenManual(selectedMapProvider, (prev, next) {
      _handleServerChange();
    });
    ref.listenManual(groupsProvider, (prev, next) {
      _handleServerChange();
    });

    ref.listenManual(
      appSettingProvider.select(
        (s) => (s.liveNotification, s.liveNotificationType, s.testUrl),
      ),
      (prev, next) {
        if (prev?.$3 != next.$3) {
          _pingSamples.clear();
          _consecutiveFailures = 0;
          ref.read(currentServerPingProvider.notifier).updatePing(0);
          _scheduleCheck(const Duration(milliseconds: 800));
        }
        if (ref.read(isStartProvider)) {
          _startHealthTimer();
        }
      },
    );

    if (ref.read(isStartProvider)) {
      _connectedAt = DateTime.now();
      _lastProxyName = _resolveProxyName();
      _startHealthTimer();
    }
  }

  String _resolveProxyName() {
    final groups = ref.read(groupsProvider);
    final selectedMap = ref.read(selectedMapProvider);
    return resolveConnectedServerName(groups: groups, selectedMap: selectedMap);
  }

  String _resolveTestUrl(
    List<Group> groups,
    String proxyName,
    String fallback,
  ) {
    // The proxies page tests a node with its own group's url. Use the same
    // one here so the card and the page show comparable numbers.
    for (final group in groups) {
      final testUrl = group.testUrl;
      if (testUrl == null || testUrl.isEmpty) continue;
      if (group.all.any((proxy) => proxy.name == proxyName)) {
        return testUrl;
      }
    }
    return fallback;
  }

  void _handleServerChange() {
    if (!ref.read(isStartProvider)) return;
    final proxyName = _resolveProxyName();
    if (proxyName == _lastProxyName) return;
    _lastProxyName = proxyName;
    _pingSamples.clear();
    _consecutiveFailures = 0;
    ref.read(currentServerPingProvider.notifier).updatePing(0);
    // Do not wait for the regular tick, and do not keep the previous
    // server's delay on screen while the new one is being tested.
    _connectedAt = null;
    _startHealthTimer();
    _scheduleCheck(const Duration(milliseconds: 800));
  }

  void _clearPing() {
    _pingSamples.clear();
    _consecutiveFailures = 0;
    ref.read(currentServerPingProvider.notifier).updatePing(0);
  }

  void _scheduleCheck(Duration delay) {
    _serverChangeTimer?.cancel();
    _serverChangeTimer = Timer(delay, () {
      if (mounted) {
        unawaited(_checkConnectionHealth());
      }
    });
  }

  void _startHealthTimer() {
    _healthTimer?.cancel();
    final isPingType = ref.read(
      appSettingProvider.select(
        (s) => s.liveNotification && s.liveNotificationType == 6,
      ),
    );
    final interval = isPingType
        ? const Duration(seconds: 4)
        : const Duration(seconds: 15);
    _healthTimer = Timer.periodic(
      interval,
      (_) => unawaited(_checkConnectionHealth()),
    );
  }

  void _stopHealthTimer() {
    _healthTimer?.cancel();
    _healthTimer = null;
  }

  int _median(List<int> values) {
    final sorted = [...values]..sort();
    final middle = sorted.length ~/ 2;
    if (sorted.length.isOdd) {
      return sorted[middle];
    }
    return ((sorted[middle - 1] + sorted[middle]) / 2).round();
  }

  Future<void> _checkConnectionHealth() async {
    if (!mounted) return;
    if (_isChecking) {
      _pendingCheck = true;
      return;
    }
    if (!ref.read(isStartProvider)) return;

    final isPingType = ref.read(
      appSettingProvider.select(
        (s) => s.liveNotification && s.liveNotificationType == 6,
      ),
    );

    // Give a fresh connection time to stabilize. A server change resets
    // _connectedAt, so it does not wait for this window.
    final minSeconds = isPingType ? 4 : 10;
    if (_connectedAt != null &&
        DateTime.now().difference(_connectedAt!).inSeconds < minSeconds) {
      return;
    }

    _isChecking = true;
    try {
      final fallbackTestUrl = ref.read(
        appSettingProvider.select((state) => state.testUrl),
      );
      final groups = ref.read(groupsProvider);
      final selectedMap = ref.read(selectedMapProvider);
      final proxyName = resolveConnectedServerName(
        groups: groups,
        selectedMap: selectedMap,
      );

      if (proxyName.isEmpty) {
        _clearPing();
        return;
      }

      final testUrl = _resolveTestUrl(groups, proxyName, fallbackTestUrl);
      final delay = await coreController.getDelay(testUrl, proxyName);

      // The user may have switched servers while the request was in flight.
      if (proxyName != _lastProxyName) {
        _pendingCheck = true;
        return;
      }

      final value = delay?.value ?? 0;
      if (value > 0) {
        _consecutiveFailures = 0;
        _pingSamples.add(value);
        if (_pingSamples.length > 3) {
          _pingSamples.removeAt(0);
        }
        // One slow sample should not turn 80 ms into 120 ms on screen.
        ref
            .read(currentServerPingProvider.notifier)
            .updatePing(_median(_pingSamples));
        unawaited(StreakManager.instance.onSuccessfulConnection());
      } else {
        _consecutiveFailures++;
        if (_consecutiveFailures >= 2) {
          _clearPing();
        }
        commonPrint.log(
          'Health check: proxy $proxyName ping failed',
          logLevel: LogLevel.warning,
        );
      }
    } catch (e) {
      _consecutiveFailures++;
      if (_consecutiveFailures >= 2) {
        _clearPing();
      }
      commonPrint.log('Health check error: $e', logLevel: LogLevel.warning);
    } finally {
      _isChecking = false;
      if (_pendingCheck) {
        _pendingCheck = false;
        unawaited(_checkConnectionHealth());
      }
    }
  }

  @override
  void dispose() {
    _stopHealthTimer();
    _serverChangeTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}
