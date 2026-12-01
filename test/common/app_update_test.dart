import 'package:fl_clash/common/app_update_manager.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('windows update arguments wait for the app to exit', () {
    expect(
      windowsUpdateArguments(4242),
      '/SILENT /SUPPRESSMSGBOXES /NORESTART /SP- /updatefrom=4242',
    );
  });
}
