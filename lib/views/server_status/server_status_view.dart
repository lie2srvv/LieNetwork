import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

import 'status_page_models.dart';
import 'status_page_service.dart';

class ServerStatusView extends StatefulWidget {
  const ServerStatusView({super.key});

  @override
  State<ServerStatusView> createState() => _ServerStatusViewState();
}

class _ServerStatusViewState extends State<ServerStatusView> {
  final ServerStatusService _service = ServerStatusService();
  late ScrollController _scrollController;
  ServerStatusState _state = const ServerStatusState(isLoading: true);
  Timer? _autoRefreshTimer;
  CancelToken? _cancelToken;
  double _pull = 0;
  double _pullStart = 0;
  bool _canPull = false;
  bool _refreshScheduled = false;

  @override
  void initState() {
    super.initState();
    _scrollController = sheetScrollController(context);
    _loadStatus();
    _autoRefreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) {
        _loadStatus();
      }
    });
  }

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
    _cancelToken?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadStatus() async {
    if (!mounted) return;
    setState(() {
      _state = ServerStatusState(
        isLoading: true,
        error: _state.error,
        monitors: _state.monitors,
        lastUpdated: _state.lastUpdated,
      );
    });

    _cancelToken?.cancel();
    final cancelToken = CancelToken();
    _cancelToken = cancelToken;
    final res = await _service.fetchStatus(cancelToken: cancelToken);
    if (!mounted || cancelToken.isCancelled) return;
    setState(() {
      _state = res;
    });
  }

  void _handlePointerDown(PointerDownEvent event) {
    final hasClients = _scrollController.hasClients;
    final atTop =
        !hasClients ||
        _scrollController.position.pixels <=
            _scrollController.position.minScrollExtent + 0.5;
    _canPull = atTop;
    _pullStart = event.position.dy;
    if (!atTop && _pull != 0) {
      setState(() => _pull = 0);
    }
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (!_canPull || _refreshScheduled) return;
    final delta = event.position.dy - _pullStart;
    final next = delta <= 0 ? 0.0 : math.min(delta, 96.0);
    if ((next - _pull).abs() < 0.5) return;
    setState(() => _pull = next);
  }

  void _handlePointerEnd() {
    _canPull = false;
    if (_pull >= 56 && !_refreshScheduled) {
      _refreshScheduled = true;
      _loadStatus().whenComplete(() {
        _refreshScheduled = false;
        if (mounted) {
          setState(() => _pull = 0);
        }
      });
    } else if (_pull != 0) {
      setState(() => _pull = 0);
    }
  }

  String _formatMoscowTime(DateTime? utcTime) {
    if (utcTime == null) return '—';
    final moscowTime = utcTime.toUtc().add(const Duration(hours: 3));
    final h = moscowTime.hour.toString().padLeft(2, '0');
    final m = moscowTime.minute.toString().padLeft(2, '0');
    final s = moscowTime.second.toString().padLeft(2, '0');
    return '$h:$m:$s MSK';
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final state = _state;
    final insets = context.listInsets;
    final showRefreshIndicator = state.isLoading || _pull > 0;
    final refreshProgress = state.isLoading
        ? 1.0
        : (_pull / 56).clamp(0.0, 1.0).toDouble();
    return Scaffold(
      title: appLocalizations.serverStatus,
      iconActions: [
        IconButtonData(
          glyph: AppGlyphs.refresh,
          tooltip: appLocalizations.update,
          isLoading: state.isLoading,
          onPressed: () => _loadStatus(),
        ),
      ],
      body: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: _handlePointerDown,
        onPointerMove: _handlePointerMove,
        onPointerUp: (_) => _handlePointerEnd(),
        onPointerCancel: (_) => _handlePointerEnd(),
        child: Stack(
          children: [
            _buildStatusList(context, state, insets),
            if (showRefreshIndicator)
              _buildRefreshIndicator(context, refreshProgress),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusList(
    BuildContext context,
    ServerStatusState state,
    ListInsets insets,
  ) {
    final appLocalizations = context.appLocalizations;
    return ListView(
      controller: _scrollController,
      shrinkWrap: true,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        insets.margin,
        context.contentTopPadding + 8,
        insets.margin,
        24 + context.bottomInset,
      ),
      children: [
        _buildOverallBanner(context, state),
        const SizedBox(height: 20),
        _buildMonitorHeader(context, state),
        const SizedBox(height: 10),
        if (state.monitors.isEmpty && state.isLoading)
          _buildLoadingSkeletons(context)
        else if (state.monitors.isEmpty)
          state.error != null
              ? _buildErrorState(context, state.error!)
              : _buildEmptyState(context)
        else
          ...state.monitors.map(
            (m) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _buildMonitorCard(context, m),
            ),
          ),
        if (state.monitors.isNotEmpty && state.error != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              appLocalizations.networkException,
              textAlign: TextAlign.center,
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: context.colorScheme.error),
            ),
          ),
      ],
    );
  }

  Widget _buildMonitorHeader(BuildContext context, ServerStatusState state) {
    final appLocalizations = context.appLocalizations;
    return Row(
      children: [
        Expanded(
          child: Text(
            appLocalizations.statusMonitors.toUpperCase(),
            style: AppTextStyle.caption1
                .of(context, emphasized: true)
                .copyWith(
                  color: context.colorScheme.onSurfaceVariant.opacity60,
                  letterSpacing: 0.8,
                ),
          ),
        ),
        if (state.monitors.isNotEmpty)
          Text(
            '${state.upCount}/${state.monitors.length}',
            style: AppTextStyle.caption1
                .of(context, emphasized: true)
                .toTabular
                .copyWith(color: context.colorScheme.onSurfaceVariant),
          ),
      ],
    );
  }

  Widget _buildRefreshIndicator(BuildContext context, double refreshProgress) {
    return Positioned(
      top: 8,
      left: 0,
      right: 0,
      child: IgnorePointer(
        child: Center(
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 120),
            opacity: refreshProgress.clamp(0.2, 1.0).toDouble(),
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: SurfaceLevel.floatingOf(
                  context.colorScheme,
                ).colorOf(context.colorScheme),
                shape: AppShape.full,
                shadows: const [
                  BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 12,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: ActivityIndicator(
                  size: 18,
                  color: context.colorScheme.primary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOverallBanner(BuildContext context, ServerStatusState state) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final bool isAllDown = state.allDown;
    final bool isDegraded = state.hasPartialIssues;
    final bool isError = state.monitors.isEmpty && state.error != null;
    final bool isChecking = state.monitors.isEmpty && state.isLoading;

    final Color statusColor;
    final Glyph glyph;
    final String title;
    final String subtitle;

    if (isError) {
      statusColor = colorScheme.error;
      glyph = AppGlyphs.error;
      title = appLocalizations.error;
      subtitle = appLocalizations.networkException;
    } else if (isChecking) {
      statusColor = colorScheme.onSurfaceVariant;
      glyph = AppGlyphs.radar;
      title = appLocalizations.statusChecking;
      subtitle = appLocalizations.serverStatusDesc;
    } else if (isAllDown) {
      statusColor = colorScheme.error;
      glyph = AppGlyphs.error;
      title = appLocalizations.statusAllDown;
      subtitle = appLocalizations.statusAllDownDesc;
    } else if (isDegraded) {
      statusColor = colorScheme.warning;
      glyph = AppGlyphs.warning;
      title = appLocalizations.statusPartialOutages;
      subtitle = appLocalizations.statusPartialOutagesDesc(
        state.upCount,
        state.monitors.length,
      );
    } else {
      statusColor = colorScheme.success;
      glyph = AppGlyphs.checkCircle;
      title = appLocalizations.statusAllSystemsOperational;
      subtitle = appLocalizations.statusAllSystemsOperationalDesc;
    }

    return DecoratedBox(
      decoration: ShapeDecoration(
        color: context.raisedSurfaceLevel.colorOf(colorScheme),
        shape: AppShape.lg,
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: ShapeDecoration(
                    color: statusColor.withValues(alpha: 0.15),
                    shape: AppShape.circle,
                  ),
                  child: GlyphIcon(glyph, size: 22, color: statusColor),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: AppTextStyle.headline
                            .of(context, emphasized: true)
                            .copyWith(color: colorScheme.onSurface),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: AppTextStyle.footnote
                            .of(context)
                            .copyWith(color: colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Text(
                  appLocalizations.statusUpdated,
                  style: AppTextStyle.caption2
                      .of(context)
                      .copyWith(color: colorScheme.onSurfaceVariant),
                ),
                const SizedBox(width: 6),
                Text(
                  _formatMoscowTime(state.lastUpdated),
                  style: AppTextStyle.caption2
                      .of(context, emphasized: true)
                      .toTabular
                      .copyWith(color: colorScheme.onSurface),
                ),
                const Spacer(),
                if (isError)
                  TextButton(
                    onPressed: state.isLoading ? null : () => _loadStatus(),
                    child: Text(appLocalizations.retry),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMonitorCard(BuildContext context, MonitorStatusData data) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final isUp = data.isUp;
    final dotColor = isUp ? colorScheme.success : colorScheme.error;
    final badgeText = isUp
        ? appLocalizations.statusOperational
        : appLocalizations.statusDown;

    final uptimeVal = data.uptime24h;
    final Color uptimeColor = uptimeVal != null && uptimeVal >= 0.99
        ? colorScheme.success
        : (uptimeVal != null && uptimeVal >= 0.95
              ? colorScheme.warning
              : colorScheme.error);

    return DecoratedBox(
      decoration: ShapeDecoration(
        color: context.raisedSurfaceLevel.colorOf(colorScheme),
        shape: AppShape.lg,
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 9,
                  height: 9,
                  decoration: ShapeDecoration(
                    color: dotColor,
                    shape: AppShape.circle,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    data.monitor.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.subheadline
                        .of(context, emphasized: true)
                        .copyWith(color: colorScheme.onSurface),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  data.uptimeText,
                  style: AppTextStyle.footnote
                      .of(context, emphasized: true)
                      .toTabular
                      .copyWith(color: uptimeColor),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: ShapeDecoration(
                    color: dotColor.withValues(alpha: 0.15),
                    shape: AppShape.sm,
                  ),
                  child: Text(
                    badgeText,
                    style: AppTextStyle.caption2
                        .of(context, emphasized: true)
                        .copyWith(color: dotColor),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _buildMonitorHistory(context, data, colorScheme),
          ],
        ),
      ),
    );
  }

  Widget _buildMonitorHistory(
    BuildContext context,
    MonitorStatusData data,
    ColorScheme colorScheme,
  ) {
    final appLocalizations = context.appLocalizations;
    final recentBeats = data.heartbeats.length > 35
        ? data.heartbeats.sublist(data.heartbeats.length - 35)
        : data.heartbeats;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (recentBeats.isEmpty)
          SizedBox(
            height: 20,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '—',
                style: AppTextStyle.caption2
                    .of(context)
                    .copyWith(color: colorScheme.onSurfaceVariant.opacity60),
              ),
            ),
          )
        else
          SizedBox(
            height: 20,
            child: Row(
              children: recentBeats.map((b) {
                final barColor = b.isUp
                    ? colorScheme.success
                    : colorScheme.error;
                return Expanded(
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 1.5),
                    decoration: ShapeDecoration(
                      color: barColor,
                      shape: AppShape.all(2),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              appLocalizations.statusCheckHistory,
              style: AppTextStyle.caption2
                  .of(context)
                  .copyWith(color: colorScheme.onSurfaceVariant.opacity60),
            ),
            if (data.latestHeartbeat != null && data.latestHeartbeat!.ping > 0)
              Text(
                '${data.latestHeartbeat!.ping.toStringAsFixed(1)} ms',
                style: AppTextStyle.caption2
                    .of(context)
                    .toTabular
                    .copyWith(color: colorScheme.onSurfaceVariant),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildLoadingSkeletons(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Column(
      children: List.generate(
        3,
        (index) => Container(
          margin: const EdgeInsets.only(bottom: 10),
          height: 86,
          decoration: ShapeDecoration(
            color: context.raisedSurfaceLevel.colorOf(colorScheme),
            shape: AppShape.lg,
          ),
        ),
      ),
    );
  }

  Widget _buildErrorState(BuildContext context, String error) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 36),
      child: Column(
        children: [
          GlyphIcon(AppGlyphs.error, size: 36, color: colorScheme.error),
          const SizedBox(height: 12),
          Text(
            appLocalizations.networkException,
            textAlign: TextAlign.center,
            style: AppTextStyle.subheadline
                .of(context, emphasized: true)
                .copyWith(color: colorScheme.onSurface),
          ),
          const SizedBox(height: 4),
          Text(
            error,
            textAlign: TextAlign.center,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.footnote
                .of(context)
                .copyWith(color: colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          TonalButton(
            label: appLocalizations.retry,
            glyph: AppGlyphs.refresh,
            onPressed: () => _loadStatus(),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 36),
      child: Center(
        child: Text(
          context.appLocalizations.statusNoMonitors,
          textAlign: TextAlign.center,
          style: AppTextStyle.footnote
              .of(context)
              .copyWith(color: colorScheme.onSurfaceVariant.opacity60),
        ),
      ),
    );
  }
}
