import 'package:fl_clash/common/l10n_labels.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/widgets/outbound_mode.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/glyph_finders.dart';
import '../../helpers/test_app.dart';
import '../../helpers/test_profiles.dart';
import 'package:prism_ui/prism_ui.dart';
import '../../helpers/host_scaffold.dart';

void main() {
  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        currentProfileProvider.overrideWithValue(Profile.normal(label: 'p')),
      ],
    );
    globalState.container = container;
  });

  tearDown(() => container.dispose());

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    double width = 360,
    double textScale = 1,
    Widget? wrapped,
  }) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: HostScaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                child: MediaQuery.withClampedTextScaling(
                  minScaleFactor: textScale,
                  maxScaleFactor: textScale,
                  child: wrapped ?? child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('the card shows Rule with the rules glyph and no other modes', (
    tester,
  ) async {
    await pump(tester, const OutboundModeCard());

    expect(find.text(Mode.rule.label), findsOneWidget);
    expect(find.byGlyph(AppGlyphs.rules), findsOneWidget);
    expect(find.text(Mode.global.label), findsNothing);
    expect(find.text(Mode.direct.label), findsNothing);
    expect(find.byType(PressRegion), findsNothing);
  });

  testWidgets('the card keeps showing Rule even if another mode is stored', (
    tester,
  ) async {
    container.dispose();
    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        currentProfileProvider.overrideWithValue(Profile.normal(label: 'p')),
        patchClashConfigProvider.overrideWithBuild(
          (_, _) => const PatchClashConfig(mode: Mode.direct),
        ),
      ],
    );
    globalState.container = container;
    await pump(tester, const OutboundModeCard());

    expect(find.text(Mode.rule.label), findsOneWidget);
    expect(find.text(Mode.direct.label), findsNothing);
    expect(container.read(patchClashConfigProvider).mode, Mode.direct);
  });

  testWidgets('the card and bar stay opaque with glass on', (tester) async {
    await pump(
      tester,
      const SizedBox.shrink(),
      wrapped: const LiquidGlassScope(
        enabled: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [OutboundModeCard(), OutboundModeBar()],
        ),
      ),
    );

    expect(find.byType(LiquidGlass), findsNothing);
    expect(find.text(Mode.rule.label), findsNWidgets(2));
  });

  testWidgets('the desktop bar fills its height and shows Rule', (
    tester,
  ) async {
    await pump(
      tester,
      const SizedBox.shrink(),
      width: 600,
      wrapped: const DashboardDensityScope(
        density: DashboardDensity.standard,
        scale: 1,
        child: SizedBox(height: 64, child: OutboundModeBar()),
      ),
    );

    expect(tester.getSize(find.byType(OutboundModeBar)).height, 64);
    expect(find.text(Mode.rule.label), findsOneWidget);
    expect(find.byGlyph(AppGlyphs.rules), findsOneWidget);
    expect(find.byType(PressRegion), findsNothing);
  });

  testWidgets('without a profile the card and bar still show Rule', (
    tester,
  ) async {
    container.dispose();
    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        currentProfileProvider.overrideWithValue(null),
      ],
    );
    globalState.container = container;
    await pump(
      tester,
      const SizedBox.shrink(),
      wrapped: const Column(
        mainAxisSize: MainAxisSize.min,
        children: [OutboundModeCard(), OutboundModeBar()],
      ),
    );

    expect(find.text(Mode.rule.label), findsNWidgets(2));
    expect(find.byType(PressRegion), findsNothing);
  });

  testWidgets('large text on a narrow phone still fits', (tester) async {
    await pump(tester, const OutboundModeCard(), width: 300, textScale: 1.4);

    expect(tester.takeException(), isNull);
  });
}
