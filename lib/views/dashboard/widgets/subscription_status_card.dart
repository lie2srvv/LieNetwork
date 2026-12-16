import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/views/dashboard/widgets/personal_account_modal.dart';
import 'package:fl_clash/views/payment/lie_payment_sheet.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';

import 'card.dart';

class SubscriptionStatusCard extends ConsumerWidget {
  const SubscriptionStatusCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final density = DashboardDensityScope.of(context);
    final mobile = !density.isDesktop;
    final currentProfile = ref.watch(currentProfileProvider);
    if (!isLieNetSubscription(currentProfile)) {
      return _buildNoSubscriptionCard(context, ref, mobile);
    }

    final info = currentProfile?.subscriptionInfo;
    final SubscriptionExpiryStatus expiryStatus = getSubscriptionExpiryStatus(
      currentProfile,
    );
    final isExpired = expiryStatus.isExpired;
    final accent = isExpired ? colorScheme.error : colorScheme.primary;
    final hasExpire = info != null && info.expire > 0;
    String expireText = '';
    if (hasExpire) {
      final expireDate = DateTime.fromMillisecondsSinceEpoch(
        info.expire * 1000,
      );
      final diff = expireDate.difference(DateTime.now());
      if (diff.isNegative) {
        expireText = '${l.statusExpired} (${expireDate.show})';
      } else if (diff.inDays > 0) {
        expireText = '${expireDate.show} (${diff.inDays} d.)';
      } else if (diff.inHours > 0) {
        expireText = '${expireDate.show} (${diff.inHours} h.)';
      } else {
        expireText = '< 1 h.';
      }
    }
    final total = info?.total ?? 0;
    final used = (info?.upload ?? 0) + (info?.download ?? 0);
    final progress = total > 0
        ? (used / total).clamp(0.0, 1.0).toDouble()
        : 0.0;
    final profileLabel = currentProfile?.label.trim() ?? '';
    final label = profileLabel.isNotEmpty ? profileLabel : 'LieNetwork';
    final subtitle = hasExpire
        ? expireText
        : (isExpired ? l.statusExpired : l.statusActive);
    final showWarning = expiryStatus.isExpiringSoon || isExpired;

    return DashboardCard(
      semanticLabel: l.personalAccount,
      onTap: () async {
        final result = await showPersonalAccountSheet(context, currentProfile);
        if (!context.mounted) return;
        if (result == 'change') {
          await showAddSubscriptionFlow(context, ref, replaceOld: true);
        } else if (result == 'add') {
          await handleSubscriptionTap(context, ref, replaceOld: true);
        }
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          DashboardCardHeader(
            glyph: AppGlyphs.key,
            title: l.personalAccount,
            chevron: true,
          ),
          SizedBox(height: mobile ? 12 : 10),
          _buildAccountSummary(context, label, subtitle, accent, isExpired),
          if (showWarning) ...[
            const SizedBox(height: 10),
            _buildWarningBanner(
              context,
              currentProfile,
              expiryStatus,
              accent,
              isExpired,
            ),
          ],
          if (total > 0) ...[
            const SizedBox(height: 12),
            _ProgressBar(value: progress, color: accent),
            const SizedBox(height: 6),
            _buildTrafficCaption(context, used, total),
          ] else if (used > 0) ...[
            const SizedBox(height: 8),
            _buildTrafficCaption(context, used, null),
          ],
        ],
      ),
    );
  }

  Widget _buildNoSubscriptionCard(
    BuildContext context,
    WidgetRef ref,
    bool mobile,
  ) {
    final l = context.appLocalizations;
    final colorScheme = context.colorScheme;
    return DashboardCard(
      semanticLabel: l.personalAccount,
      onTap: () async {
        await handleSubscriptionTap(context, ref, replaceOld: true);
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          DashboardCardHeader(
            glyph: AppGlyphs.key,
            title: l.personalAccount,
            chevron: true,
          ),
          SizedBox(height: mobile ? 12 : 10),
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: ShapeDecoration(
                  color: colorScheme.primary.withValues(alpha: 0.15),
                  shape: AppShape.all(AppCorner.md),
                ),
                child: GlyphIcon(
                  AppGlyphs.key,
                  size: 20,
                  color: colorScheme.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l.tapToInsertSubscription,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.subheadline.of(
                        context,
                        emphasized: true,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      l.subscriptionFromClipboardHint,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: DashboardText.label(context),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAccountSummary(
    BuildContext context,
    String label,
    String subtitle,
    Color accent,
    bool isExpired,
  ) {
    final colorScheme = context.colorScheme;
    return Row(
      children: [
        Container(
          width: 38,
          height: 38,
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            color: accent.withValues(alpha: 0.15),
            shape: AppShape.all(AppCorner.md),
          ),
          child: GlyphIcon(
            isExpired ? AppGlyphs.warning : AppGlyphs.key,
            size: 20,
            color: accent,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.subheadline.of(context, emphasized: true),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.caption1
                    .of(context)
                    .copyWith(
                      color: isExpired
                          ? colorScheme.error
                          : colorScheme.onSurfaceVariant,
                    ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildWarningBanner(
    BuildContext context,
    Profile? currentProfile,
    SubscriptionExpiryStatus expiryStatus,
    Color accent,
    bool isExpired,
  ) {
    final l = context.appLocalizations;
    final colorScheme = context.colorScheme;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: isExpired
            ? colorScheme.error.withValues(alpha: 0.12)
            : colorScheme.warning.withValues(alpha: 0.12),
        shape: AppShape.md.copyWith(
          side: BorderSide(
            color: isExpired
                ? colorScheme.error.withValues(alpha: 0.3)
                : colorScheme.warning.withValues(alpha: 0.35),
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          children: [
            GlyphIcon(
              isExpired ? AppGlyphs.warning : AppGlyphs.clock,
              size: 16,
              color: accent,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                expiryStatus.dynamicWarningText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.caption1
                    .of(context, emphasized: true)
                    .copyWith(color: accent),
              ),
            ),
            const SizedBox(width: 6),
            PressSurface(
              onPressed: () {
                showLiePaymentDialog(
                  context,
                  currentProfile: currentProfile,
                  isRenewal: true,
                );
              },
              shape: AppShape.full,
              fill: Colors.transparent,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Text(
                l.renew,
                style: AppTextStyle.caption1
                    .of(context, emphasized: true)
                    .copyWith(color: accent),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTrafficCaption(BuildContext context, int used, int? total) {
    final text = total != null && total > 0
        ? '${used.traffic.show} / ${total.traffic.show}'
        : used.traffic.show;
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: Text(text, style: DashboardText.label(context).toTabular),
    );
  }
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.value, required this.color});

  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return ClipRSuperellipse(
      borderRadius: AppRadius.full,
      child: SizedBox(
        height: 5,
        child: Stack(
          children: [
            Positioned.fill(
              child: ColoredBox(
                color: colorScheme.primary.withValues(alpha: 0.12),
              ),
            ),
            FractionallySizedBox(
              widthFactor: value.clamp(0.0, 1.0),
              child: SizedBox.expand(
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: color,
                    shape: AppShape.full,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
