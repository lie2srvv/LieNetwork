import 'dart:io';

import 'package:fl_clash/enum/enum.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/widgets.dart' show TextSpan;

import 'appimage_helper_install.dart';

import 'app_localizations.dart';
import 'app_ports.dart';
import 'dialog.dart';
import 'linux_paths.dart';
import 'print.dart';
import 'system.dart';

bool isLinuxRoot() {
  if (!Platform.isLinux) return true;
  try {
    final result = Process.runSync('id', ['-u']);
    return result.exitCode == 0 && result.stdout.toString().trim() == '0';
  } catch (_) {
    return false;
  }
}

String getLinuxCurrentExecutable() {
  final envAppImage = Platform.environment['APPIMAGE'];
  if (envAppImage != null && envAppImage.isNotEmpty) {
    return envAppImage;
  }
  return Platform.resolvedExecutable;
}

Future<bool> canSudoWithoutPassword() async {
  try {
    final result = await Process.run('sudo', [
      '-n',
      resolveLinuxWrapperPath(),
      '--check',
    ]);
    return result.exitCode == 0;
  } catch (_) {
    return false;
  }
}

typedef InputProcessRunner =
    Future<ProcessResult> Function(
      String executable,
      List<String> arguments,
      String input,
    );

typedef PasswordPrompt = Future<String?> Function();
typedef PayloadRunner =
    Future<ProcessResult> Function(
      String executable,
      List<String> arguments,
      List<List<int>> files,
    );

/// pkexec exits 127 when it cannot obtain an authorization at all, which is
/// what happens without a polkit agent, as under many tiling window managers;
/// 126 is the user dismissing the dialog and is final.
const _pkexecNotAuthorized = 127;

class LinuxElevation {
  @visibleForTesting
  ProcessRunner run = Process.run;

  @visibleForTesting
  InputProcessRunner runWithInput = _runWithInput;

  @visibleForTesting
  PasswordPrompt askPassword = _askPassword;

  @visibleForTesting
  Future<bool> Function() confirmAppImageInstall = _confirmAppImageInstall;

  @visibleForTesting
  PayloadRunner runPayload = _runPayload;

  Future<bool> migrateAppImage(AppImageHelperPayload payload) async {
    if (!await confirmAppImageInstall()) return false;
    try {
      final result = await runPayload(
        '/usr/bin/pkexec',
        payload.arguments,
        payload.files,
      );
      if (result.exitCode != _pkexecNotAuthorized) {
        return _succeeded('/usr/bin/pkexec', result);
      }
    } on ProcessException catch (error) {
      commonPrint.log(
        'pkexec is unavailable: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
    }

    try {
      final cached = await run('/usr/bin/sudo', ['-n', '-v']);
      if (cached.exitCode != 0) {
        final password = await askPassword();
        if (password == null) return false;
        final auth = await runWithInput('/usr/bin/sudo', [
          '-S',
          '-p',
          '',
          '-v',
        ], '$password\n');
        if (!_succeeded('sudo authorization', auth)) return false;
      }
      final result = await runPayload('/usr/bin/sudo', [
        '-n',
        '--',
        ...payload.arguments,
      ], payload.files);
      return _succeeded('sudo installer', result);
    } on ProcessException catch (error) {
      commonPrint.log(
        'sudo is unavailable: ${compactError(error)}',
        logLevel: LogLevel.error,
      );
      return false;
    }
  }

  static Future<bool> _confirmAppImageInstall() async {
    await windowPort?.show();
    return await dialogs.showMessage(
          message: TextSpan(
            text: currentAppLocalizations.appImageHelperInstallPrompt,
          ),
          confirmText: currentAppLocalizations.installUpdate,
        ) ==
        true;
  }

  static Future<ProcessResult> _runPayload(
    String executable,
    List<String> arguments,
    List<List<int>> files,
  ) async {
    final process = await Process.start(
      executable,
      arguments,
      workingDirectory: '/',
    );
    final stdout = process.stdout.transform(systemEncoding.decoder).join();
    final stderr = process.stderr.transform(systemEncoding.decoder).join();
    try {
      await process.stdin.addStream(Stream.fromIterable(files));
      await process.stdin.close();
    } on IOException {
      // Authentication may end before the payload is consumed.
    }
    return ProcessResult(
      process.pid,
      await process.exitCode,
      await stdout,
      await stderr,
    );
  }

  Future<bool> elevate(List<String> command) async {
    try {
      final result = await run('pkexec', command);
      if (result.exitCode != _pkexecNotAuthorized) {
        return _succeeded('pkexec', result);
      }
      commonPrint.log(
        'pkexec could not ask for authorization, falling back to sudo: '
        '${result.stderr.toString().trim()}',
        logLevel: LogLevel.warning,
      );
    } on ProcessException catch (error) {
      commonPrint.log(
        'pkexec is unavailable, falling back to sudo: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
    }
    return _sudo(command);
  }

  Future<bool> _sudo(List<String> command) async {
    try {
      final cached = await run('sudo', ['-n', '--', ...command]);
      if (cached.exitCode == 0) {
        return true;
      }
      final probe = await run('sudo', ['-n', 'true']);
      if (probe.exitCode == 0) {
        return _succeeded('sudo', cached);
      }
      final password = await askPassword();
      if (password == null) {
        return false;
      }
      final result = await runWithInput('sudo', [
        '-S',
        '-p',
        '',
        '--',
        ...command,
      ], '$password\n');
      return _succeeded('sudo', result);
    } on ProcessException catch (error) {
      commonPrint.log(
        'sudo is unavailable: ${compactError(error)}',
        logLevel: LogLevel.error,
      );
      return false;
    }
  }

  bool _succeeded(String executable, ProcessResult result) {
    if (result.exitCode != 0) {
      commonPrint.log(
        '$executable exited with ${result.exitCode}: '
        '${result.stderr.toString().trim()}',
        logLevel: LogLevel.error,
      );
    }
    return result.exitCode == 0;
  }

  static Future<ProcessResult> _runWithInput(
    String executable,
    List<String> arguments,
    String input,
  ) async {
    final process = await Process.start(executable, arguments);
    final stdout = process.stdout.transform(systemEncoding.decoder).join();
    final stderr = process.stderr.transform(systemEncoding.decoder).join();
    try {
      process.stdin.write(input);
      await process.stdin.close();
    } on IOException {
      // A sudo that needed no password may have exited before reading it.
    }
    return ProcessResult(
      process.pid,
      await process.exitCode,
      await stdout,
      await stderr,
    );
  }

  static Future<String?> _askPassword() async {
    await windowPort?.show();
    return dialogs.showPasswordInput(
      title: currentAppLocalizations.sudoPasswordTitle,
    );
  }
}

final linuxElevation = LinuxElevation();
