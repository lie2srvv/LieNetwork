import 'dart:async';
import 'dart:math' as math;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/manager/streak_manager.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

const _flameActive = Color(0xFFFF4500);
const _flameLight = Color(0xFFFFB74D);
const _flameGlow = Color(0xFFFF5722);
const _flameGold = Color(0xFFFACC15);
const _flameBackground = Color(0xFF2C150A);

class DashboardFlameFab extends StatefulWidget {
  const DashboardFlameFab({super.key});

  @override
  State<DashboardFlameFab> createState() => _DashboardFlameFabState();
}

class _DashboardFlameFabState extends State<DashboardFlameFab>
    with SingleTickerProviderStateMixin {
  Timer? _milestoneDismissTimer;
  late final AnimationController _pulseController;
  late final Animation<double> _pulseAnimation;
  final _milestonePortal = OverlayPortalController();
  final _milestoneLink = LayerLink();

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
    _pulseAnimation = Tween<double>(begin: 0.94, end: 1.06).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
    StreakManager.instance.pendingMilestoneNotifier.addListener(
      _onMilestoneChanged,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _milestonePortal.show();
      }
    });
  }

  @override
  void dispose() {
    _milestoneDismissTimer?.cancel();
    StreakManager.instance.pendingMilestoneNotifier.removeListener(
      _onMilestoneChanged,
    );
    _pulseController.dispose();
    super.dispose();
  }

  void _onMilestoneChanged() {
    final milestone = StreakManager.instance.pendingMilestoneNotifier.value;
    if (milestone == null) {
      _milestoneDismissTimer?.cancel();
      return;
    }
    _milestoneDismissTimer?.cancel();
    _milestoneDismissTimer = Timer(const Duration(seconds: 10), () {
      if (mounted) {
        StreakManager.instance.dismissMilestone(milestone);
      }
    });
  }

  Future<void> _showStreakSheet(BuildContext context) {
    return showSheet<void>(
      context: context,
      builder: (_) => const _StreakSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<StreakState>(
      valueListenable: StreakManager.instance.streakNotifier,
      builder: (context, streakState, _) {
        final isActive = streakState.isActiveToday;
        final count = streakState.count;
        final colorScheme = context.colorScheme;
        return OverlayPortal(
          controller: _milestonePortal,
          overlayChildBuilder: (context) {
            return ValueListenableBuilder<int?>(
              valueListenable: StreakManager.instance.pendingMilestoneNotifier,
              builder: (context, milestone, _) {
                if (milestone == null) {
                  return const SizedBox.shrink();
                }
                return CompositedTransformFollower(
                  link: _milestoneLink,
                  showWhenUnlinked: false,
                  targetAnchor: Alignment.bottomRight,
                  followerAnchor: Alignment.topRight,
                  offset: const Offset(0, 10),
                  child: _MilestoneBanner(milestone: milestone),
                );
              },
            );
          },
          child: CompositedTransformTarget(
            link: _milestoneLink,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _showStreakSheet(context),
              child: Semantics(
                button: true,
                label: context.appLocalizations.streakFlameTitle,
                child: Container(
                  height: 44,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: ShapeDecoration(
                    color: isActive
                        ? _flameBackground
                        : colorScheme.surfaceContainerHighest.withValues(
                            alpha: 0.92,
                          ),
                    shape: AppShape.all(22).copyWith(
                      side: BorderSide(
                        color: isActive
                            ? _flameGlow.withValues(alpha: 0.8)
                            : colorScheme.outline.withValues(alpha: 0.2),
                        width: isActive ? 1.8 : 1.0,
                      ),
                    ),
                    shadows: [
                      if (isActive)
                        BoxShadow(
                          color: _flameGlow.withValues(alpha: 0.35),
                          blurRadius: 10,
                          spreadRadius: 1,
                          offset: const Offset(0, 2),
                        ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '$count',
                        style:
                            AppTextStyle.custom(
                              context,
                              size: 15,
                              leading: 15,
                              weight: FontWeight.w800,
                            ).copyWith(
                              color: isActive
                                  ? _flameLight
                                  : colorScheme.onSurfaceVariant.withValues(
                                      alpha: 0.6,
                                    ),
                            ),
                      ),
                      const SizedBox(width: 4),
                      AnimatedBuilder(
                        animation: _pulseAnimation,
                        builder: (_, child) => Transform.scale(
                          scale: isActive ? _pulseAnimation.value : 1,
                          child: child,
                        ),
                        child: CustomPaint(
                          size: const Size.square(22),
                          painter: FlamePainter(active: isActive),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _MilestoneBanner extends StatelessWidget {
  const _MilestoneBanner({required this.milestone});

  final int milestone;

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    return Container(
      constraints: const BoxConstraints(maxWidth: 280),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: ShapeDecoration(
        gradient: const LinearGradient(colors: [_flameGlow, Color(0xFFFF9800)]),
        shape: AppShape.all(20),
        shadows: [
          BoxShadow(
            color: _flameGlow.withValues(alpha: 0.4),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '🎉',
            style: AppTextStyle.custom(context, size: 16, leading: 20),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              l.streakMilestoneCongrats(milestone),
              style: AppTextStyle.footnote
                  .of(context, emphasized: true)
                  .copyWith(color: Colors.white),
            ),
          ),
          const SizedBox(width: 6),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => StreakManager.instance.dismissMilestone(milestone),
            child: const SizedBox(
              width: 24,
              height: 24,
              child: Center(
                child: GlyphIcon(
                  AppGlyphs.close,
                  size: 16,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StreakSheet extends StatelessWidget {
  const _StreakSheet();

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    return Scaffold(
      title: l.streakFlameTitle,
      body: ValueListenableBuilder<StreakState>(
        valueListenable: StreakManager.instance.streakNotifier,
        builder: (context, state, _) => _buildContent(context, state),
      ),
    );
  }

  Widget _buildContent(BuildContext context, StreakState state) {
    final l = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final isActive = state.isActiveToday;
    final restoresLeft = math.max(0, 3 - state.restoresUsedThisMonth);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        24,
        context.contentTopPadding,
        24,
        24 + context.bottomInset,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHero(context, state),
          const SizedBox(height: 12),
          Text(
            l.streakFlameTitle,
            textAlign: TextAlign.center,
            style: AppTextStyle.title2.of(context, emphasized: true),
          ),
          const SizedBox(height: 6),
          Text(
            isActive ? l.streakActiveToday : l.streakInactiveToday,
            textAlign: TextAlign.center,
            style: AppTextStyle.subheadline
                .of(context, emphasized: true)
                .copyWith(
                  color: isActive ? const Color(0xFF22C55E) : colorScheme.error,
                ),
          ),
          if (state.canRestore) ...[
            const SizedBox(height: 16),
            _buildRestoreButton(context),
          ],
          const SizedBox(height: 8),
          Text(
            l.streakRestoresLeft(restoresLeft),
            textAlign: TextAlign.center,
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
                ),
          ),
          const SizedBox(height: 18),
          const Divider(),
          const SizedBox(height: 8),
          Text(
            l.streakRuleTitle,
            style: AppTextStyle.headline.of(context, emphasized: true),
          ),
          const SizedBox(height: 8),
          _RuleLine(text: l.streakRuleTime),
          const SizedBox(height: 6),
          _RuleLine(text: l.streakRuleStorage),
          const SizedBox(height: 6),
          _RuleLine(text: l.streakRuleRestore),
        ],
      ),
    );
  }

  Widget _buildHero(BuildContext context, StreakState state) {
    final colorScheme = context.colorScheme;
    final isActive = state.isActiveToday;
    return Center(
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (isActive)
            Container(
              width: 132,
              height: 132,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: _flameGlow.withValues(alpha: 0.28),
                    blurRadius: 36,
                    spreadRadius: 10,
                  ),
                ],
              ),
            ),
          CustomPaint(
            size: const Size.square(126),
            painter: FlamePainter(active: isActive),
          ),
          Positioned(
            bottom: 24,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              decoration: ShapeDecoration(
                color: isActive
                    ? Colors.black.withValues(alpha: 0.7)
                    : colorScheme.surface.withValues(alpha: 0.88),
                shape: AppShape.all(14).copyWith(
                  side: BorderSide(
                    color: isActive
                        ? _flameGold
                        : colorScheme.outline.withValues(alpha: 0.4),
                    width: 1.5,
                  ),
                ),
              ),
              child: Text(
                '${state.count}',
                style:
                    AppTextStyle.custom(
                      context,
                      size: 22,
                      leading: 24.2,
                      weight: FontWeight.w800,
                    ).copyWith(
                      color: isActive
                          ? const Color(0xFFFFEB3B)
                          : colorScheme.onSurfaceVariant,
                    ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRestoreButton(BuildContext context) {
    final l = context.appLocalizations;
    return Center(
      child: FilledButton.icon(
        style: const ButtonStyle(
          backgroundColor: WidgetStatePropertyAll(_flameGlow),
          foregroundColor: WidgetStatePropertyAll(Colors.white),
          padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        ),
        onPressed: () async {
          final success = await StreakManager.instance.restoreStreak();
          if (!context.mounted) return;
          dialogs.showBanner(
            success ? l.streakRestoredSuccess : l.streakNoRestoresLeft,
            level: success ? BannerLevel.success : BannerLevel.error,
          );
        },
        icon: const GlyphIcon(AppGlyphs.refresh, size: 18, fill: 1),
        label: Text(l.streakRestoreButton),
      ),
    );
  }
}

class _RuleLine extends StatelessWidget {
  const _RuleLine({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: AppTextStyle.subheadline
          .of(context)
          .copyWith(height: 1.35, color: context.colorScheme.onSurfaceVariant),
    );
  }
}

/// A small layered flame drawn with plain paths so it needs no icon font.
class FlamePainter extends CustomPainter {
  const FlamePainter({required this.active});

  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    Path outer() => Path()
      ..moveTo(w * 0.50, h * 0.05)
      ..cubicTo(w * 0.62, h * 0.19, w * 0.83, h * 0.35, w * 0.83, h * 0.60)
      ..cubicTo(w * 0.83, h * 0.82, w * 0.68, h * 0.95, w * 0.50, h * 0.95)
      ..cubicTo(w * 0.32, h * 0.95, w * 0.17, h * 0.82, w * 0.17, h * 0.60)
      ..cubicTo(w * 0.17, h * 0.44, w * 0.27, h * 0.37, w * 0.34, h * 0.25)
      ..cubicTo(w * 0.36, h * 0.36, w * 0.42, h * 0.40, w * 0.44, h * 0.30)
      ..cubicTo(w * 0.45, h * 0.20, w * 0.48, h * 0.12, w * 0.50, h * 0.05)
      ..close();

    final outerPaint = Paint()
      ..shader = active
          ? const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFFFFB300), _flameActive, Color(0xFFD84315)],
            ).createShader(Offset.zero & size)
          : null
      ..color = active
          ? const Color(0xFFFFFFFF)
          : const Color(0xFF8A8A8E).withValues(alpha: 0.45);
    canvas.drawPath(outer(), outerPaint);

    if (active) {
      final inner = Path()
        ..moveTo(w * 0.50, h * 0.36)
        ..cubicTo(w * 0.60, h * 0.47, w * 0.66, h * 0.57, w * 0.66, h * 0.68)
        ..cubicTo(w * 0.66, h * 0.81, w * 0.59, h * 0.88, w * 0.50, h * 0.88)
        ..cubicTo(w * 0.41, h * 0.88, w * 0.34, h * 0.81, w * 0.34, h * 0.68)
        ..cubicTo(w * 0.34, h * 0.57, w * 0.40, h * 0.49, w * 0.50, h * 0.36)
        ..close();
      final innerPaint = Paint()
        ..color = const Color(0xFFFFE082).withValues(alpha: 0.9);
      canvas.drawPath(inner, innerPaint);
    }
  }

  @override
  bool shouldRepaint(covariant FlamePainter oldDelegate) =>
      oldDelegate.active != active;
}
