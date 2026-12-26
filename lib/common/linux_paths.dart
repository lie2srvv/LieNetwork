import 'dart:io';

/// Канонические пути установки на Linux.
const String _linuxWrapperPath = '/usr/local/bin/lienet';

/// Пути предыдущих версий. Пока установки не переехали, root-скрипт заменяет
/// их симлинками на канонические — так старые ярлыки, автозапуск и прошлые
/// сборки продолжают работать.
const String _linuxLegacyWrapperPath = '/usr/local/bin/lievpn';

/// Обёртка ставится только root-ом, поэтому на непереехавшей системе может
/// существовать лишь старый путь. Новый путь имеет приоритет.
String resolveLinuxWrapperPath() {
  if (File(_linuxWrapperPath).existsSync()) {
    return _linuxWrapperPath;
  }
  if (File(_linuxLegacyWrapperPath).existsSync()) {
    return _linuxLegacyWrapperPath;
  }
  return _linuxWrapperPath;
}

bool privateFuseMountAt(String directory, String mountInfo) {
  final escaped = directory
      .replaceAll(r'\', r'\134')
      .replaceAll(' ', r'\040')
      .replaceAll('\t', r'\011')
      .replaceAll('\n', r'\012');
  for (final line in mountInfo.split('\n')) {
    final parts = line.split(' - ');
    if (parts.length != 2) continue;
    final mount = parts.first.split(' ');
    final fs = parts.last.split(' ');
    if (mount.length < 6 || mount[4] != escaped || fs.length != 3) continue;
    if (fs.first != 'fuse' && !fs.first.startsWith('fuse.')) continue;
    final options = fs.last.split(',');
    if (options.contains('allow_other') || options.contains('allow_root')) {
      return false;
    }
    for (final option in options) {
      if (option.startsWith('user_id=')) {
        return (int.tryParse(option.substring(8)) ?? 0) > 0;
      }
    }
  }
  return false;
}

Future<bool> helperOnPrivateAppImageMount(String helperPath) async {
  if (!Platform.isLinux || !Platform.environment.containsKey('APPIMAGE')) {
    return false;
  }
  try {
    final mounts = await File('/proc/self/mountinfo').readAsString();
    return privateFuseMountAt(File(helperPath).parent.path, mounts);
  } on IOException {
    return false;
  } on FormatException {
    return false;
  }
}

bool isArchPackageBinary({required bool linux, required String executable}) =>
    linux && executable == '/usr/lib/lienetwork/LieNetwork';
