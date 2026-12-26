import 'package:fl_clash/common/app_update.dart';
import 'package:fl_clash/common/linux_paths.dart';
import 'package:fl_clash/manager/app_update_manager.dart';
import 'package:fl_clash/manager/in_app_update_dialog.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';

void main() {
  test('only the pacman-managed executable uses native package updates', () {
    const binary = '/usr/lib/lienetwork/LieNetwork';
    expect(isArchPackageBinary(linux: true, executable: binary), isTrue);
    expect(isArchPackageBinary(linux: false, executable: binary), isFalse);
    for (final path in [
      '/tmp/.mount_LieNetwork/LieNetwork',
      '/opt/LieNetwork/LieNetwork',
      '/home/user/squashfs-root/LieNetwork',
    ]) {
      expect(isArchPackageBinary(linux: true, executable: path), isFalse);
    }
  });

  testWidgets(
    'native update only opens official release on request, even on retry',
    (tester) async {
      final previous = launchReleasePage;
      addTearDown(() => launchReleasePage = previous);
      final opened = <Uri>[];
      launchReleasePage = (url) async {
        opened.add(url);
        return false;
      };
      await tester.pumpWidget(
        const TestApp(
          child: InAppUpdateDialog(
            archPackage: true,
            updateInfo: AppUpdateInfo(
              version: '1.4.5',
              downloadUrl: 'https://example.invalid/ignore.AppImage',
            ),
          ),
        ),
      );
      final button = find.text('Download (.pkg.tar.zst)');
      expect(button, findsOneWidget);
      expect(opened, isEmpty);
      final official = Uri.parse(
        'https://github.com/lie2srvv/LieNetwork/releases/tag/v1.4.5',
      );
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(opened, [official]);
      expect(find.text(official.toString()), findsOneWidget);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(opened, [official, official]);
    },
  );
}
