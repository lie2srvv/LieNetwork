import 'dart:io';

/// Backport of concord-net/concord@681f54bb28278a28875bfd8bf2304e551f71a5ec.
/// Keep the existing app/core ABI instead of pulling intervening upstream changes.
const concordPin = '1a5fa60285bc2a864a5cd539c55a81f13b31eba0';
const concordPatch = 'tool/patches/concord-quickjs-0.15.patch';
const _caPath = 'assets/ca-certificates.crt';
// Official curl CA file SHA-256 a41b5d356aea97a529fe27e0f7316d2f9d946d75927476cf9cf1b90637d00505.
const _releaseCaBlob = '4b694a502b526edd85a9c888b3ec72e6287437b4';

String _git(Directory dir, List<String> args) {
  final result = Process.runSync('git', ['-C', dir.path, ...args]);
  if (result.exitCode != 0) {
    throw StateError('Concord: git ${args.first} failed: ${result.stderr}');
  }
  return (result.stdout as String).trimRight();
}

String _canonical(Directory dir) {
  final name = dir.resolveSymbolicLinksSync();
  return Platform.isWindows ? name.toLowerCase() : name;
}

List<String> _names(String records) =>
    records.split('\x00').where((name) => name.isNotEmpty).toList();

/// Applies the pinned security patch once per worktree. Never resets user files.
/// Git's filtered blob IDs also work with Windows checkouts using autocrlf.
void prepareConcord({
  required Directory root,
  required Directory workspace,
  String pin = concordPin,
  String patchName = concordPatch,
}) {
  final patch = File('${root.path}/$patchName').absolute;
  final blobs = <String, (String, String)>{};
  final headers = RegExp(
    r'^diff --git a/([\w./-]+) b/\1\r?\nindex ([0-9a-f]{40})\.\.([0-9a-f]{40}) 100644\r?$',
    multiLine: true,
  );
  for (final m in headers.allMatches(patch.readAsStringSync())) {
    blobs[m[1]!] = (m[2]!, m[3]!);
  }
  if (blobs.isEmpty) throw StateError('Concord: no versioned patch blobs.');
  if (_git(root, ['ls-tree', 'HEAD', '--', 'concord']) !=
      '160000 commit $pin\tconcord') {
    throw StateError(
      'Concord: parent gitlink does not match the reviewed pin.',
    );
  }
  if (_canonical(workspace) !=
          _canonical(
            Directory(_git(workspace, ['rev-parse', '--show-toplevel'])),
          ) ||
      _git(workspace, ['rev-parse', 'HEAD']) != pin) {
    throw StateError('Concord: expected initialized submodule at $pin.');
  }
  final lockPath = _git(workspace, [
    'rev-parse',
    '--path-format=absolute',
    '--git-path',
    'lienetwork-quickjs.lock',
  ]);
  final lock = File(lockPath).openSync(mode: FileMode.append);
  try {
    lock.lockSync(FileLock.blockingExclusive);
    if (_git(workspace, ['diff', '--cached', '--name-only', '-z']).isNotEmpty) {
      throw StateError(
        'Concord: staged changes present; leaving them untouched.',
      );
    }
    final unexpected = {
      ..._names(_git(workspace, ['diff', '--name-only', '-z', 'HEAD'])),
      ..._names(
        _git(workspace, ['ls-files', '--others', '--exclude-standard', '-z']),
      ),
    }.where((f) => !blobs.containsKey(f)).toSet();
    if (unexpected.remove(_caPath) &&
        _git(workspace, ['hash-object', '--no-filters', _caPath]) !=
            _releaseCaBlob) {
      throw StateError(
        'Concord: modified CA bundle is not the verified release bundle.',
      );
    }
    if (unexpected.isNotEmpty) {
      throw StateError(
        'Concord: unexpected changes: ${unexpected.join(', ')}; leaving them untouched.',
      );
    }
    if (_git(workspace, ['diff', '--summary', 'HEAD']).isNotEmpty) {
      throw StateError(
        'Concord: file mode/type changed; leaving it untouched.',
      );
    }
    List<String> actual() => _git(workspace, [
      'hash-object',
      '--',
      ...blobs.keys,
    ]).split('\n').map((line) => line.trim()).toList();
    bool matches(List<String> hashes, int side) {
      if (hashes.length != blobs.length) return false;
      var index = 0;
      return blobs.values.every(
        (b) => hashes[index++] == (side == 0 ? b.$1 : b.$2),
      );
    }

    final hashes = actual();
    if (matches(hashes, 1)) return;
    if (!matches(hashes, 0)) {
      throw StateError(
        'Concord: local edits or partial patch; leaving them untouched.',
      );
    }
    _git(workspace, ['apply', '--check', '--whitespace=nowarn', patch.path]);
    _git(workspace, ['apply', '--whitespace=nowarn', patch.path]);
    if (!matches(actual(), 1)) {
      throw StateError('Concord: backport validation failed.');
    }
  } finally {
    lock.closeSync();
  }
}
