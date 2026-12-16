import 'package:fl_clash/manager/app_manager.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('never shows an environment banner', (tester) async {
    for (final env in ['stable', 'pre', 'dev']) {
      globalState.appEnv = env;
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: AppEnvManager(child: SizedBox(key: Key('child'))),
        ),
      );

      expect(find.byKey(const Key('child')), findsOneWidget);
      expect(find.byType(Banner), findsNothing);
    }
  });
}
