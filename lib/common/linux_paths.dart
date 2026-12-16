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
