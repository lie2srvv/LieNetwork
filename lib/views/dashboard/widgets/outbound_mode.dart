import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/widgets.dart';

import 'card.dart';

Glyph outboundModeGlyphOf(Mode mode) => switch (mode) {
  Mode.rule => AppGlyphs.rules,
  Mode.global => AppGlyphs.proxies,
  Mode.direct => AppGlyphs.target,
};

void changeOutboundMode(WidgetRef ref, Mode mode) {
  if (mode != Mode.rule) return;
  if (ref.read(patchClashConfigProvider).mode == Mode.rule) return;
  ref.read(setupActionProvider.notifier).changeMode(Mode.rule);
}

class OutboundModeCard extends ConsumerWidget {
  const OutboundModeCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final tone = DashboardColors.of(context).tone;
    return DashboardCard(
      semanticLabel: appLocalizations.outboundMode,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DashboardCardHeader(
            glyph: AppGlyphs.split,
            title: appLocalizations.outbound,
          ),
          const SizedBox(height: 12),
          DecoratedBox(
            decoration: ShapeDecoration(
              color: tone,
              shape: AppShape.all(AppCorner.md),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 8,
                children: [
                  const GlyphIcon(AppGlyphs.rules, size: 18),
                  Text(
                    Mode.rule.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.subheadline.of(
                      context,
                      emphasized: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The desktop control row's mode display; its content sits as far in from
/// the card's ends as from its edges so corners stay concentric.
class OutboundModeBar extends ConsumerWidget {
  const OutboundModeBar({super.key});

  static const _inset = 8.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final density = DashboardDensityScope.of(context);
    final appLocalizations = context.appLocalizations;
    final style = AppTextStyle.subheadline.of(context, emphasized: true);
    return DashboardCard(
      semanticLabel: appLocalizations.outboundMode,
      padding: EdgeInsetsDirectional.fromSTEB(
        dashboardCardPadding(density).left,
        _inset,
        _inset,
        _inset,
      ),
      child: Row(
        spacing: 16,
        children: [
          GlyphIcon(
            AppGlyphs.split,
            size: 18,
            color: context.colorScheme.onSurfaceVariant,
          ),
          Expanded(
            child: Text(
              appLocalizations.outbound,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: DashboardText.cardTitle(context),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              const GlyphIcon(
                AppGlyphs.rules,
                size: 18,
                color: Color(0xFF10B981),
              ),
              Text(
                Mode.rule.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.copyWith(color: const Color(0xFF10B981)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
