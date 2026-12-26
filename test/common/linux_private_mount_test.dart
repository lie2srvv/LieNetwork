import 'package:fl_clash/common/linux_paths.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const directory = '/tmp/.mount_Lie Network';
  String entry(String type, String options) =>
      r'80 45 0:80 / /tmp/.mount_Lie\040Network ro,nosuid,nodev - '
      '$type AppImage ro,$options';

  test('private user FUSE mount hides the bundled helper from root', () {
    expect(
      privateFuseMountAt(
        directory,
        entry('fuse.LieNetwork.AppImage', 'user_id=1000,group_id=1000'),
      ),
      isTrue,
    );
  });

  test('does not block a root-accessible mount or native package', () {
    for (final line in [
      entry('fuse.image', 'user_id=0'),
      entry('fuse.image', 'user_id=1000,allow_other'),
      entry('fuse.image', 'allow_root,user_id=1000'),
      entry('ext4', 'user_id=1000'),
      entry('fuse.image', 'user_id=invalid'),
      entry('fuse.image', 'group_id=1000'),
      'unrecognised mountinfo',
    ]) {
      expect(privateFuseMountAt(directory, line), isFalse, reason: line);
    }
    expect(
      privateFuseMountAt('/opt/LieNetwork', entry('fuse', 'user_id=1000')),
      isFalse,
    );
  });
}
