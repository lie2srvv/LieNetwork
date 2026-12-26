import 'dart:io';

import 'package:setup_hooks/src/concord_patch.dart';
import 'package:test/test.dart';

void main() {
  late Directory root, core;
  late String pin;
  File file(Directory d, String name) => File('${d.path}/$name');
  String git(Directory d, List<String> args) {
    final r = Process.runSync('git', ['-C', d.path, ...args]);
    if (r.exitCode != 0) throw StateError('git: ${r.stderr}');
    return r.stdout as String;
  }

  void init(Directory d) {
    git(d, ['init', '-q']);
    git(d, ['config', 'user.name', 'Fixture']);
    git(d, ['config', 'user.email', 'fixture@example.invalid']);
    git(d, ['config', 'core.autocrlf', 'false']);
  }

  void prepare([Directory? src]) => prepareConcord(
    root: root,
    workspace: src ?? core,
    pin: pin,
    patchName: 'backport.patch',
  );
  setUp(() {
    root = Directory.systemTemp.createTempSync('lienet_patch_');
    core = Directory('${root.path}/concord')..createSync();
    init(root);
    init(core);
    for (final name in ['first', 'second', 'unrelated']) {
      file(core, name).writeAsStringSync('before\n');
    }
    git(core, ['add', '.']);
    git(core, ['commit', '-qm', 'core fixture']);
    pin = git(core, ['rev-parse', 'HEAD']).trim();
    git(root, ['update-index', '--add', '--cacheinfo', '160000,$pin,concord']);
    git(root, ['commit', '-qm', 'fixture pin']);
    for (final name in ['first', 'second']) {
      file(core, name).writeAsStringSync('after\n');
    }
    file(
      root,
      'backport.patch',
    ).writeAsStringSync(git(core, ['diff', '--full-index']));
    for (final name in ['first', 'second']) {
      file(core, name).writeAsStringSync('before\n');
    }
  });
  tearDown(() => root.deleteSync(recursive: true));
  test('applies the exact two blobs once and a repeat is a no-op', () {
    prepare();
    final first = git(core, ['diff', '--full-index']);
    prepare();
    expect(git(core, ['diff', '--full-index']), first);
    expect(file(core, 'first').readAsStringSync(), 'after\n');
    expect(file(core, 'second').readAsStringSync(), 'after\n');
  });
  test('leaves a partial backport untouched', () {
    file(core, 'first').writeAsStringSync('after\n');
    expect(prepare, throwsStateError);
    expect(file(core, 'second').readAsStringSync(), 'before\n');
  });
  test('preserves unrelated and staged user edits', () {
    file(core, 'unrelated').writeAsStringSync('mine\n');
    expect(prepare, throwsStateError);
    expect(file(core, 'unrelated').readAsStringSync(), 'mine\n');
    git(core, ['add', 'unrelated']);
    expect(prepare, throwsStateError);
    expect(file(core, 'first').readAsStringSync(), 'before\n');
  });
  test('requires an actual checkout and the exact parent gitlink', () {
    final exported = Directory('${root.path}/export')..createSync();
    expect(() => prepare(exported), throwsStateError);
    git(core, ['commit', '--allow-empty', '-qm', 'other pin']);
    expect(prepare, throwsStateError);
    pin = git(core, ['rev-parse', 'HEAD']).trim();
    expect(prepare, throwsStateError);
  });
}
