import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/views/server_status/server_status_modal.dart';
import 'package:fl_clash/views/server_status/status_page_service.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';

import 'card.dart';

class ServerStatusCard extends ConsumerStatefulWidget {
  const ServerStatusCard({super.key});

  @override
  ConsumerState<ServerStatusCard> createState() => _ServerStatusCardState();
}

class _ServerStatusCardState extends ConsumerState<ServerStatusCard> {
  final ServerStatusService _service = ServerStatusService();
  Timer? _timer;
  CancelToken? _cancelToken;
  bool _isLoading = true;
  int _upCount = 0;
  int _totalCount = 0;
  bool _isAllDown = false;
  List<bool> _monitorUp = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_fetchQuickStatus());
    _timer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (mounted) {
        unawaited(_fetchQuickStatus());
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _cancelToken?.cancel();
    super.dispose();
  }

  Future<void> _fetchQuickStatus() async {
    if (!mounted) return;
    if (_totalCount == 0) {
      setState(() => _isLoading = true);
    }
    final cancelToken = CancelToken();
    _cancelToken = cancelToken;
    final status = await _service.fetchStatus(cancelToken: cancelToken);
    if (!mounted || cancelToken.isCancelled) return;
    setState(() {
      _isLoading = false;
      _totalCount = status.monitors.length;
      _upCount = status.upCount;
      _isAllDown = status.allDown;
      _monitorUp = status.monitors
          .map((monitor) => monitor.isUp)
          .toList(growable: false);
    });
  }

  Future<void> _openStatus() async {
    await showServerStatusSheet(context);
    if (mounted) {
      unawaited(_fetchQuickStatus());
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final density = DashboardDensityScope.of(context);
    final mobile = !density.isDesktop;
    final initialLoading = _isLoading && _totalCount == 0;

    final (:statusColor, :glyph, :statusTitle) = _statusOf(
      context,
      colorScheme,
      initialLoading,
    );

    return DashboardCard(
      semanticLabel: l.serverStatus,
      onTap: _openStatus,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          DashboardCardHeader(
            glyph: AppGlyphs.radar,
            title: l.serverStatus,
            chevron: true,
            trailing: [
              DashboardIconButton(
                glyph: AppGlyphs.refresh,
                tooltip: l.update,
                onPressed: _isLoading ? null : _fetchQuickStatus,
              ),
            ],
          ),
          SizedBox(height: mobile ? 12 : 10),
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: ShapeDecoration(
                  color: statusColor.withValues(alpha: 0.15),
                  shape: AppShape.all(AppCorner.md),
                ),
                child: initialLoading
                    ? SizedBox.square(
                        dimension: 20,
                        child: ActivityIndicator(size: 20, color: statusColor),
                      )
                    : GlyphIcon(glyph, size: 20, color: statusColor),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      statusTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.subheadline
                          .of(context, emphasized: true)
                          .copyWith(color: statusColor),
                    ),
                    if (_totalCount == 0 && !_isLoading) ...[
                      const SizedBox(height: 2),
                      Text(
                        l.serverStatusDesc,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: DashboardText.label(context),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (_monitorUp.isNotEmpty) ...[
            SizedBox(height: mobile ? 12 : 10),
            Row(
              children: [
                for (final (index, isUp) in _monitorUp.indexed) ...[
                  if (index > 0) const SizedBox(width: 4),
                  Expanded(
                    child: Container(
                      height: 5,
                      decoration: ShapeDecoration(
                        color: isUp ? colorScheme.success : colorScheme.error,
                        shape: AppShape.full,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  ({Color statusColor, Glyph glyph, String statusTitle}) _statusOf(
    BuildContext context,
    ColorScheme colorScheme,
    bool initialLoading,
  ) {
    final l = context.appLocalizations;
    if (initialLoading) {
      return (
        statusColor: colorScheme.primary,
        glyph: AppGlyphs.radar,
        statusTitle: l.statusChecking,
      );
    }
    if (_isAllDown && _totalCount > 0) {
      return (
        statusColor: colorScheme.error,
        glyph: AppGlyphs.error,
        statusTitle: l.statusAllDown,
      );
    }
    if (_totalCount > 0 && _upCount < _totalCount) {
      return (
        statusColor: colorScheme.warning,
        glyph: AppGlyphs.warning,
        statusTitle: l.statusPartialOutagesDesc(_upCount, _totalCount),
      );
    }
    if (_totalCount > 0) {
      return (
        statusColor: colorScheme.success,
        glyph: AppGlyphs.checkCircle,
        statusTitle: l.statusAllAvailable(_totalCount),
      );
    }
    return (
      statusColor: colorScheme.onSurfaceVariant,
      glyph: AppGlyphs.info,
      statusTitle: l.statusNoMonitors,
    );
  }
}
