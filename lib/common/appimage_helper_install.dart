import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

const _maxArtifactBytes = 256 * 1024 * 1024;
const _members = [
  'FlClashHelperService',
  'FlClashCore',
  'libconcord_tsnet.so',
  'manifest.json',
];

// The caller authorizes this exact fixed operation, trusting the running
// release. Digests bind payload bytes to that release, not to an independent
// signing identity. No user-writable pathname is passed to the privileged code.
const appImageInstallScript = r'''
set -eu
PATH=/usr/bin:/bin
export PATH
umask 077
stage=
cleanup() {
  result=$?
  trap - EXIT
  if [ -n "$stage" ]; then rm -rf -- "$stage"; fi
  if [ "$result" -eq 0 ]; then exit 0; else exit 1; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
[ "$(id -u)" = 0 ]
[ "$#" -eq 8 ]
stage=$(mktemp -d /var/lib/lienetwork-install.XXXXXXXX)
cd "$stage"
for name in FlClashHelperService FlClashCore libconcord_tsnet.so manifest.json; do
  digest=$1
  length=$2
  shift 2
  case "$digest" in *[!0-9a-f]*|'') exit 1;; esac
  [ "${#digest}" -eq 64 ]
  case "$length" in *[!0-9]*|'') exit 1;; esac
  [ "$length" -gt 0 ] && [ "$length" -le 268435456 ] || exit 1
  head -c "$length" > "$name"
  [ "$(wc -c < "$name")" -eq "$length" ]
  printf '%s  %s\n' "$digest" "$name" | sha256sum --check --status
done
[ "$(head -c 1 | wc -c)" -eq 0 ]
chmod 0700 FlClashHelperService
./FlClashHelperService install
''';

final class AppImageHelperPayload {
  AppImageHelperPayload._(this.arguments, this.files);

  final List<String> arguments;
  final List<Uint8List> files;

  static Future<AppImageHelperPayload> fromBundle(String directory) async {
    Future<Uint8List> readRegular(String name) async {
      final path = p.join(directory, name);
      if (await FileSystemEntity.type(path, followLinks: false) !=
          FileSystemEntityType.file) {
        throw const FormatException('Missing regular AppImage artifact');
      }
      final file = File(path);
      final size = await file.length();
      if (size <= 0 || size > _maxArtifactBytes) {
        throw const FormatException('Invalid AppImage artifact size');
      }
      final data = await file.readAsBytes();
      if (data.length != size) {
        throw const FormatException('AppImage artifact size changed');
      }
      return data;
    }

    final manifest = await readRegular('manifest.json');
    final decoded = jsonDecode(utf8.decode(manifest));
    if (decoded is! Map ||
        decoded['artifactSha256'] is! Map ||
        decoded['files'] is! List) {
      throw const FormatException('Missing AppImage artifact digests');
    }
    final hashes = decoded['artifactSha256'] as Map;
    if (hashes['FlClashCore'] != decoded['coreSha256']) {
      throw const FormatException('AppImage core digest mismatch');
    }
    final arguments = [
      '/bin/sh',
      '-c',
      appImageInstallScript,
      'lienetwork-install',
    ];
    final files = <Uint8List>[];
    for (final name in _members) {
      final data = name == 'manifest.json' ? manifest : await readRegular(name);
      final digest = sha256.convert(data).toString();
      if (name != 'manifest.json' &&
          (hashes[name] != digest ||
              !(decoded['files'] as List).contains(name))) {
        throw const FormatException('Invalid AppImage artifact digest');
      }
      arguments.addAll([digest, data.length.toString()]);
      files.add(data);
    }
    return AppImageHelperPayload._(arguments, files);
  }
}
