import 'dart:math' as math;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/rules/add_rules_view.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'flow.dart';
import 'grid.dart';
import 'layout.dart';
import 'style.dart';
import 'widget_registry.dart';
import 'widgets/widgets.dart';

const _maxColumnWidth = 440.0;
const _gridColumns = 4;

/// The phone lists the saved cards, a mid-width window flows them into two
/// columns, and a wide one keeps a fixed grid whose third row is the saved
/// cells.
enum _Layout {
  phone,
  flow,
  grid;

  static _Layout of(Size size) {
    if (!DashboardDensity.of(size).isDesktop) {
      return phone;
    }
    return dashboardColumnsOf(size.width) == _gridColumns ? grid : flow;
  }
}

class DashboardView extends ConsumerStatefulWidget {
  const DashboardView({super.key, this.platform});

  /// The host's platform when null.
  final SupportPlatform? platform;

  @override
  ConsumerState<DashboardView> createState() => _DashboardViewState();
}

class _DashboardViewState extends ConsumerState<DashboardView> {
  late final ScrollController _controller;

  @override
  void initState() {
    super.initState();
    _controller = sheetScrollController(context);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final platform = widget.platform ?? SupportPlatform.currentPlatform;
    ref.watch(viewSizeProvider);
    ref.watch(sideWidthProvider);
    final scale = math.max(1.0, MediaQuery.textScalerOf(context).scale(1));
    final gap = cardSpacingOf(context, ref.watch(viewModeProvider));
    final appLocalizations = context.appLocalizations;
    return Scaffold(
      backgroundColor: DashboardColors.of(context).page,
      title: appLocalizations.dashboard,
      statusActions: const [LiveStatusButton()],
      iconActions: [
        IconButtonData(
          glyph: AppGlyphs.listAdd,
          tooltip: appLocalizations.addRules,
          onPressed: () => BaseNavigator.push(context, const AddRulesView()),
        ),
      ],
      // The providers learn a resize a frame late, too late for the cards.
      body: Stack(
        fit: StackFit.expand,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final room = constraints.biggest / scale;
              final shown = _Layout.of(room);
              return DashboardDensityScope(
                density: DashboardDensity.of(room),
                scale: scale,
                child: switch (shown) {
                  _Layout.phone => _MobileDashboard(
                    controller: _controller,
                    platform: platform,
                    gap: gap,
                  ),
                  _Layout.flow => _FlowDashboard(platform: platform, gap: gap),
                  _Layout.grid => _DesktopDashboard(
                    platform: platform,
                    gap: gap,
                  ),
                },
              );
            },
          ),
          PositionedDirectional(
            end: 20,
            bottom: 20 + MediaQuery.paddingOf(context).bottom,
            child: const DashboardFlameFab(),
          ),
        ],
      ),
    );
  }
}

EdgeInsetsDirectional _desktopPaddingOf(BuildContext context) =>
    EdgeInsetsDirectional.fromSTEB(
      16,
      context.contentTopPadding,
      24,
      24 + MediaQuery.paddingOf(context).bottom,
    );

class _FlowDashboard extends ConsumerWidget {
  const _FlowDashboard({required this.platform, required this.gap});

  final SupportPlatform platform;
  final double gap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = normalizeDashboardWidgets(
      ref.watch(
        dashboardStateProvider.select((state) => state.dashboardWidgets),
      ),
    );
    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: _desktopPaddingOf(context),
      child: DashboardFlow(
        widgets: [
          for (final widget in saved)
            if (widget.addable && widget.platforms.contains(platform)) widget,
        ],
        twoColumns: true,
        gap: gap,
        cardBuilder: (widget) =>
            RepaintBoundary(child: widget.gridCard(gap: gap)),
      ),
    );
  }
}

/// Four columns fill the window, the tables taking what the rows above them
/// leave; a window too short for the tables gets the summary cards instead,
/// so no list scrolls inside a page that scrolls.
class _DesktopDashboard extends ConsumerWidget {
  const _DesktopDashboard({required this.platform, required this.gap});

  final SupportPlatform platform;
  final double gap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final density = DashboardDensityScope.of(context);
    final scale = DashboardDensityScope.scaleOf(context);
    final heights = DashboardRowHeights(density, scale);
    const slots = defaultDashboardSlots;
    final base = _desktopPaddingOf(context);
    final tablesHeight = connectionsTableMinHeight(density, scale);
    return LayoutBuilder(
      builder: (context, constraints) {
        final room =
            constraints.maxWidth - base.horizontal - gap * (_gridColumns - 1);
        final column = math.min(room / _gridColumns, _maxColumnWidth * scale);
        final inset = (room - column * _gridColumns) / 2;
        final padding = base.copyWith(
          start: base.start + inset,
          end: base.end + inset,
        );
        double span(int columns) => column * columns + gap * (columns - 1);
        Widget row(List<(int, Widget)> cards) => Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: gap,
          children: [
            for (final (columns, card) in cards)
              SizedBox(
                width: span(columns),
                child: RepaintBoundary(child: card),
              ),
          ],
        );
        final switches =
            DashboardWidget.networkTakeover.platforms.contains(platform)
            ? const [
                (2, NetworkTakeoverTile(TakeoverSwitch.systemProxy)),
                (2, NetworkTakeoverTile(TakeoverSwitch.tun)),
              ]
            : const [(4, VpnTile())];
        final summaries = row(const [
          (2, ConnectionStatsCard()),
          (2, ProxyGroupsSummaryCard()),
        ]);
        final cellsTop = padding.top + heights.top + heights.control + gap * 2;
        final rowsHeight = cellsTop + heights.middle + gap + padding.bottom;
        final tablesFit = constraints.maxHeight >= rowsHeight + tablesHeight;
        final fills = constraints.maxHeight >= rowsHeight + heights.summary;
        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: SizedBox(
            height: fills ? constraints.maxHeight : null,
            child: Padding(
              padding: padding,
              child: Column(
                spacing: gap,
                children: [
                  SizedBox(
                    height: heights.top,
                    child: row([
                      (2, const StatusCard()),
                      (
                        2,
                        row(const [
                          (1, SpeedCard(direction: TrafficDirection.upload)),
                          (1, SpeedCard(direction: TrafficDirection.download)),
                        ]),
                      ),
                    ]),
                  ),
                  SizedBox(height: heights.control, child: row(switches)),
                  SizedBox(
                    height: heights.middle,
                    child: row([
                      for (final slot in slots) (1, slot.gridCard(gap: gap)),
                    ]),
                  ),
                  if (tablesFit)
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: gap,
                        children: const [
                          Expanded(
                            flex: 3,
                            child: RepaintBoundary(
                              child: ConnectionsTableCard(),
                            ),
                          ),
                          Expanded(
                            flex: 2,
                            child: RepaintBoundary(child: ProxyGroupsCard()),
                          ),
                        ],
                      ),
                    )
                  else if (fills)
                    Expanded(child: summaries)
                  else
                    SizedBox(height: heights.summary, child: summaries),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _MobileDashboard extends ConsumerWidget {
  const _MobileDashboard({
    required this.controller,
    required this.platform,
    required this.gap,
  });

  final ScrollController controller;
  final SupportPlatform platform;
  final double gap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = normalizeDashboardWidgets(
      ref.watch(
        dashboardStateProvider.select((state) => state.dashboardWidgets),
      ),
    );
    final top = context.contentTopPadding;
    final bottom = 16 + context.bottomInset;
    return CustomScrollView(
      controller: controller,
      slivers: [
        SliverLayoutBuilder(
          builder: (context, constraints) {
            final side = dashboardMobileSideOf(constraints.crossAxisExtent);
            return SliverPadding(
              padding: EdgeInsetsDirectional.fromSTEB(
                side,
                top,
                side,
                bottom,
              ),
              // A lazy list estimates the cards it has not laid out from the
              // ones it has; cards this uneven move the scroll end as it goes.
              sliver: SliverToBoxAdapter(
                child: DashboardFlow(
                  widgets: [
                    for (final widget in saved)
                      if (widget.addable && widget.platforms.contains(platform))
                        widget,
                  ],
                  twoColumns: false,
                  gap: gap,
                  cardBuilder: (widget) =>
                      _OnScreen(child: RepaintBoundary(child: widget.card)),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

/// Stops a card's tickers, polls and provider updates out of view, where an
/// update still costs Impeller a frame of the whole screen.
class _OnScreen extends StatefulWidget {
  const _OnScreen({required this.child});

  final Widget child;

  @override
  State<_OnScreen> createState() => _OnScreenState();
}

class _OnScreenState extends State<_OnScreen> {
  ScrollPosition? _position;
  var _shown = true;
  var _checkPending = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    if (position != _position) {
      _position?.removeListener(_checkAfterLayout);
      _position = position?..addListener(_checkAfterLayout);
    }
  }

  @override
  void dispose() {
    _position?.removeListener(_checkAfterLayout);
    super.dispose();
  }

  // Only layout places the card, and a card above can move it unscrolled.
  void _checkAfterLayout() {
    if (_checkPending) {
      return;
    }
    _checkPending = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _checkPending = false;
      _check();
    });
  }

  void _check() {
    final box = mounted ? context.findRenderObject() : null;
    if (box is! RenderBox || !box.hasSize || !box.attached) {
      return;
    }
    final RenderObject? viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport is! RenderBox) {
      return;
    }
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(viewport),
      Offset.zero & box.size,
    );
    final shown = rect.overlaps(Offset.zero & viewport.size);
    if (shown != _shown) {
      setState(() => _shown = shown);
    }
  }

  @override
  Widget build(BuildContext context) {
    _checkAfterLayout();
    return TickerMode(enabled: _shown, child: widget.child);
  }
}
