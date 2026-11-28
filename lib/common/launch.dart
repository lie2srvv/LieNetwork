import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:launch_at_startup/launch_at_startup.dart';

import 'constant.dart';
import 'linux_paths.dart';
import 'system.dart';

class AutoLaunch {
  static AutoLaunch? _instance;

  AutoLaunch._internal() {
    _setupLauncher();
  }

  void _setupLauncher() {
    final appPath = system.isLinux
        ? resolveLinuxWrapperPath()
        : Platform.resolvedExecutable;
    launcher.setup(appName: appName, appPath: appPath);
  }

  /// Перечитывает путь обёртки после переезда на новый путь установки.
  Future<void> refresh() async {
    if (!system.isLinux) {
      return;
    }
    final wasEnabled = await launcher.isEnabled();
    _setupLauncher();
    if (wasEnabled) {
      await launcher.enable();
    }
  }

  factory AutoLaunch() {
    _instance ??= AutoLaunch._internal();
    return _instance!;
  }

  @visibleForTesting
  static LaunchAtStartup launcher = launchAtStartup;

  Future<bool> get isEnable async {
    return launcher.isEnabled();
  }

  Future<bool> enable() async {
    return launcher.enable();
  }

  Future<bool> disable() async {
    return launcher.disable();
  }

  Future<void> updateStatus(bool isAutoLaunch) async {
    if (kDebugMode) {
      return;
    }
    _setupLauncher();
    final isEnable = await this.isEnable;
    if (isAutoLaunch == isEnable) {
      return;
    }
    if (isAutoLaunch) {
      await enable();
      return;
    }
    await disable();
  }
}

final autoLaunch = AutoLaunch();
