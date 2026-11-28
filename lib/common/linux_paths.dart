import 'dart:io';

/// Канонические пути установки на Linux.
const String linuxWrapperPath = '/usr/local/bin/lienet';
const String linuxConfigDir = '/etc/lienet';
const String linuxTargetFilePath = '$linuxConfigDir/appimage_path';

/// Пути предыдущих версий. Пока установки не переехали, root-скрипт заменяет
/// их симлинками на канонические — так старые ярлыки, автозапуск и прошлые
/// сборки продолжают работать.
const String linuxLegacyWrapperPath = '/usr/local/bin/lievpn';
const String linuxLegacyConfigDir = '/etc/lievpn';

/// Обёртка ставится только root-ом, поэтому на непереехавшей системе может
/// существовать лишь старый путь. Новый путь имеет приоритет.
String resolveLinuxWrapperPath() {
  if (File(linuxWrapperPath).existsSync()) {
    return linuxWrapperPath;
  }
  if (File(linuxLegacyWrapperPath).existsSync()) {
    return linuxLegacyWrapperPath;
  }
  return linuxWrapperPath;
}
