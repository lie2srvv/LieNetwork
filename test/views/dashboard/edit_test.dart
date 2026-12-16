import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/dashboard.dart';
import 'package:fl_clash/views/dashboard/widget_registry.dart';
import 'package:fl_clash/views/dashboard/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/glyph_finders.dart';
import '../../helpers/test_app.dart';
import '../../helpers/test_profiles.dart';

void main() {
  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer(
      overrides: [profilesProvider.overrideWith(TestProfiles.new)],
    );
    globalState.container = container;
  });

  tearDown(() => container.dispose());

  Future<void> pumpDashboard(
    WidgetTester tester, {
    SupportPlatform platform = SupportPlatform.Android,
    Size size = const Size(412, 1400),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    container.read(viewSizeProvider.notifier).value = size;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(child: DashboardView(platform: platform)),
      ),
    );
    await tester.pump();
  }

  Future<void> teardown(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  }

  void expectNoRemovedCards() {
    expect(find.text('Service status'), findsNothing);
    expect(find.text('Memory info'), findsNothing);
    expect(find.text('Traffic usage'), findsNothing);
  }

  test('the removed cards are not addable and render nothing', () {
    for (final card in const [
      DashboardWidget.serviceStatus,
      DashboardWidget.memoryInfo,
      DashboardWidget.usageToday,
    ]) {
      expect(card.addable, isFalse);
    }
    expect(DashboardWidget.outboundMode.addable, isFalse);
    expect(DashboardWidget.profiles.addable, isTrue);
    expect(
      DashboardWidget.serviceStatus.card,
      isA<SizedBox>(),
    );
  });

  testWidgets('the dashboard has no edit action or editing UI', (tester) async {
    await pumpDashboard(tester);

    expect(find.byTooltip('Edit'), findsNothing);
    expect(find.byTooltip('Done'), findsNothing);
    expect(find.byGlyph(AppGlyphs.edit), findsNothing);
    expect(find.text('Available to add'), findsNothing);
    expectNoRemovedCards();

    await teardown(tester);
  });

  testWidgets('the phone shows the four LieNet cards in fixed order', (
    tester,
  ) async {
    await pumpDashboard(tester, size: const Size(412, 1800));

    final subscription = find.byType(SubscriptionStatusCard);
    final server = find.byType(ServerStatusCard);
    final profiles = find.byType(ProfilesCard);
    final intranet = find.byType(IntranetIpCard);
    for (final card in [subscription, server, profiles, intranet]) {
      expect(card, findsOneWidget);
    }
    expectNoRemovedCards();
    final tops = [
      for (final card in [subscription, server, profiles, intranet])
        tester.getTopLeft(card).dy,
    ];
    expect(tops, orderedEquals([...tops]..sort()));
    expect(tops.toSet(), hasLength(4));

    await teardown(tester);
  });

  testWidgets('the mid-width flow keeps the four cards in fixed order', (
    tester,
  ) async {
    await pumpDashboard(
      tester,
      platform: SupportPlatform.MacOS,
      size: const Size(800, 1800),
    );

    final subscription = find.byType(SubscriptionStatusCard);
    final server = find.byType(ServerStatusCard);
    final profiles = find.byType(ProfilesCard);
    final intranet = find.byType(IntranetIpCard);
    for (final card in [subscription, server, profiles, intranet]) {
      expect(card, findsOneWidget);
    }
    expectNoRemovedCards();
    expect(
      tester.getTopLeft(subscription).dy,
      lessThan(tester.getTopLeft(server).dy),
    );
    expect(
      tester.getTopLeft(server).dy,
      lessThan(tester.getTopLeft(profiles).dy),
    );
    expect(
      tester.getTopLeft(intranet).dy,
      tester.getTopLeft(profiles).dy,
    );
    expect(
      tester.getTopLeft(profiles).dx,
      lessThan(tester.getTopLeft(intranet).dx),
    );

    await teardown(tester);
  });

  testWidgets('the wide grid keeps the four cards in fixed order', (
    tester,
  ) async {
    await pumpDashboard(
      tester,
      platform: SupportPlatform.MacOS,
      size: const Size(1220, 900),
    );

    final cards = [
      find.byType(SubscriptionStatusCard),
      find.byType(ServerStatusCard),
      find.byType(ProfilesCard),
      find.byType(IntranetIpCard),
    ];
    for (final card in cards) {
      expect(card, findsOneWidget);
    }
    expectNoRemovedCards();
    final lefts = [for (final card in cards) tester.getTopLeft(card).dx];
    expect(lefts, orderedEquals([...lefts]..sort()));
    expect(
      {for (final card in cards) tester.getTopLeft(card).dy},
      hasLength(1),
    );

    await teardown(tester);
  });
}
