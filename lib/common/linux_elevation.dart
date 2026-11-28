import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';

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

Future<bool> setupPasswordlessRootOnce() async {
  final currentExec = getLinuxCurrentExecutable();
  final sourceCore = appPath.bundledCorePath;

  // Staging core binary to /tmp for pkexec access
  final stagePath = '/tmp/.lienet_core_stage_$pid';
  try {
    if (await File(sourceCore).exists()) {
      await File(sourceCore).copy(stagePath);
    }
  } catch (_) {}

  final setupScript = '''
set -e
mkdir -p "$linuxConfigDir"
echo "$currentExec" > "$linuxTargetFilePath"
chmod 644 "$linuxTargetFilePath"

mkdir -p /opt/flclash
if [ -f "$stagePath" ]; then
    mv -f "$stagePath" /opt/flclash/FlClashCore
fi
if [ -f /opt/flclash/FlClashCore ]; then
    chown root:root /opt/flclash/FlClashCore
    chmod 4755 /opt/flclash/FlClashCore
    setcap cap_net_admin,cap_net_bind_service,cap_sys_ptrace,cap_dac_read_search,cap_dac_override+ep /opt/flclash/FlClashCore 2>/dev/null || true
fi

cat << 'EOF' > "$linuxWrapperPath"
#!/bin/bash
if [ "\$1" = "--check" ]; then
    exit 0
fi

CONFIG_DIR="$linuxConfigDir"
TARGET_FILE="$linuxTargetFilePath"

if [ "\$1" = "--set-target" ] && [ -n "\$2" ]; then
    mkdir -p "\$CONFIG_DIR"
    echo "\$2" > "\$TARGET_FILE"
    chmod 644 "\$TARGET_FILE"
    exit 0
fi

APP_PATH=""
if [ -f "\$TARGET_FILE" ]; then
    APP_PATH=\$(cat "\$TARGET_FILE")
fi

if [ -z "\$APP_PATH" ] || [ ! -f "\$APP_PATH" ]; then
    echo "LieNetwork executable not found at \$APP_PATH" >&2
    exit 1
fi

# Ensure GUI runs in user session context so D-Bus and Wayland work properly
if [ "\$(id -u)" -eq 0 ] && [ -n "\$SUDO_USER" ] && [ "\$SUDO_USER" != "root" ]; then
    exec sudo -u "\$SUDO_USER" "\$APP_PATH" "\$@"
fi

exec "\$APP_PATH" "\$@"
EOF

chmod 755 "$linuxWrapperPath"

# Старый путь остаётся рабочим: файлы заменяются ссылками на новые.
if [ -x "$linuxWrapperPath" ] && [ -s "$linuxTargetFilePath" ]; then
    if [ -d "$linuxLegacyConfigDir" ] && [ ! -L "$linuxLegacyConfigDir" ]; then
        rm -f "$linuxLegacyConfigDir/appimage_path" 2>/dev/null || true
        rmdir "$linuxLegacyConfigDir" 2>/dev/null || true
    fi
    ln -sfn "$linuxConfigDir" "$linuxLegacyConfigDir" 2>/dev/null || true
    ln -sfn "$linuxWrapperPath" "$linuxLegacyWrapperPath" 2>/dev/null || true
fi
''';

  try {
    final result =
        await Process.run('pkexec', ['/bin/bash', '-c', setupScript]);
    return result.exitCode == 0;
  } catch (e) {
    commonPrint.log('pkexec setup failed: $e', logLevel: LogLevel.error);
    return false;
  } finally {
    try {
      final f = File(stagePath);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}

Future<bool> handleLinuxElevation(List<String> args) async {
  // GUI must run in user desktop session to preserve D-Bus session and Wayland integration.
  // TUN privileges are delegated directly to /opt/flclash/FlClashCore.
  return false;
}
