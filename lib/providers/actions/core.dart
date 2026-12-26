part of '../action.dart';

@Riverpod(keepAlive: true)
class CoreAction extends _$CoreAction {
  CoreController get _core => ref.read(coreHandlerProvider);

  @override
  void build() {}

  Future<void> initCore() async {
    final state = (await _core.api.engineStatus()).state;
    // A failed init is also reported as "failed"; it is not proof of an
    // initialized home. Concord accepts re-init of the same home.
    final isInit = switch (state) {
      EngineState.initialized ||
      EngineState.configured ||
      EngineState.running => true,
      EngineState.created || EngineState.failed => false,
      EngineState.unknown => throw StateError('Unknown Core lifecycle state'),
    };
    await _loadCapabilities();

    final version = ref.read(versionProvider);
    if (!isInit) {
      await _core.init(version);
    } else {
      await ref.read(providersProvider.notifier).syncProviders();
    }
  }

  Future<void> _loadCapabilities() async {
    try {
      final capabilities = await _core.api.getCapabilities();
      ref.read(coreCapabilitiesStateProvider.notifier).value = capabilities;
    } catch (error) {
      commonPrint.log(
        'core capabilities unavailable: ${compactError(error)}',
        logLevel: coreFailureLogLevel(error),
      );
    }
  }

  Future<bool> startCore() async {
    ref.read(coreStatusProvider.notifier).value = CoreStatus.connecting;
    try {
      final result = await startLifecycle();
      return await _applyLifecycleResult(result);
    } catch (error) {
      _markStopped(error);
      dialogs.showBanner(
        ref.read(coreStopReasonProvider) ?? '',
        level: BannerLevel.error,
      );
      return false;
    }
  }

  void _markStopped(Object error) {
    ref.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    final reason = userFacingErrorMessage(error, currentAppLocalizations);
    ref.read(coreStopReasonProvider.notifier).value = reason.isEmpty
        ? null
        : reason;
  }

  @protected
  Future<CoreLifecycleResult> startLifecycle() {
    return _core.start();
  }

  @protected
  Future<CoreLifecycleResult> restartLifecycle() {
    return _core.restart();
  }

  Object? _initialization;
  bool get isInitializing => _initialization != null;

  Future<bool> _applyLifecycleResult(CoreLifecycleResult result) async {
    if (result.outcome == CoreLifecycleOutcome.superseded) {
      return false;
    }
    ref
        .read(setupActionProvider.notifier)
        ._refuseUnprivilegedTun(result.session);
    // Keep observers off the new session until its init RPC has succeeded.
    // Crash events remain actionable while that RPC is pending.
    final operation = _initialization = Object();
    try {
      await initCore();
      if (!identical(_initialization, operation) ||
          ref.read(coreStatusProvider) != CoreStatus.connecting) {
        return false;
      }
    } finally {
      if (identical(_initialization, operation)) _initialization = null;
    }
    ref.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    if (ref.read(patchClashConfigProvider).mitm.enable) {
      unawaited(ref.read(mitmTrustStateProvider.notifier).refresh());
    }
    return true;
  }

  Future<void> reportNetworkChange() async {
    if (ref.read(coreStatusProvider) != CoreStatus.connected) {
      return;
    }
    try {
      await _core.api.updateNetwork(interfaceChanged: true);
    } catch (error) {
      commonPrint.log(
        'reportNetworkChange error: $error',
        logLevel: coreFailureLogLevel(error),
      );
    }
  }

  Future<void> crash() async {
    await _core.api.debugCrash();
  }

  /// Completes with the final outcome of the restart this call joined.
  Future<bool> restartCore() =>
      ref.read(setupActionProvider.notifier).restartCore();

  /// A restart's step that replaces the Core; false when a newer operation
  /// superseded it.
  Future<bool> _relaunch() async {
    // Only then, so a restart of a lost Core is asked for at once.
    if (ref.read(coreStatusProvider) == CoreStatus.connected) {
      await ref.read(usageActionProvider.notifier).collectLast();
    }
    ref.read(coreStatusProvider.notifier).value = CoreStatus.connecting;
    return _applyLifecycleResult(await restartLifecycle());
  }
}
