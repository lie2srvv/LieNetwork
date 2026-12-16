import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/scan.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/payment/lie_payment_sheet.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum _AddSubscriptionChoice { qrcode, url }

/// Adds the LieNet profile behind [rawInput], makes it current, and when
/// [replaceOld] is set removes the profile that was current before it.
Future<bool> activateLieNetSubscriptionUrl(
  WidgetRef ref,
  String rawInput, {
  bool replaceOld = true,
  bool fromClipboard = false,
}) async {
  final l = currentAppLocalizations;
  final extracted = extractLieNetUrl(rawInput) ?? rawInput.trim();
  if (extracted.isEmpty || !isValidLieNetSubscriptionUrl(extracted)) {
    dialogs.showBanner(l.notLieNetSubscription, level: BannerLevel.error);
    return false;
  }

  if (fromClipboard) {
    dialogs.showBanner(l.subscriptionActivating, level: BannerLevel.info);
  }

  final oldCurrent = ref.read(currentProfileProvider);
  final before = {for (final profile in ref.read(profilesProvider)) profile.id};
  final action = ref.read(profilesActionProvider.notifier);

  try {
    await action.addProfileFromLink(extracted);
  } catch (error) {
    commonPrint.log(
      'activate subscription failed: $error',
      logLevel: LogLevel.warning,
    );
    dialogs.showBanner(l.subscriptionInvalidOrEmpty, level: BannerLevel.error);
    return false;
  }

  Profile? created;
  for (final profile in ref.read(profilesProvider)) {
    if (!before.contains(profile.id)) {
      created = profile;
      break;
    }
  }

  if (created == null) {
    dialogs.showBanner(l.subscriptionInvalidOrEmpty, level: BannerLevel.error);
    return false;
  }

  ref.read(currentProfileIdProvider.notifier).value = created.id;

  if (replaceOld && oldCurrent != null && oldCurrent.id != created.id) {
    try {
      await action.deleteProfile(oldCurrent.id);
    } catch (error) {
      commonPrint.log(
        'remove replaced profile failed: $error',
        logLevel: LogLevel.warning,
      );
    }
  }
  return true;
}

/// Refreshes [profile] with the upstream profile action. Returns whether the
/// profile's update date or subscription info changed.
Future<bool> updateLieNetProfile(WidgetRef ref, Profile profile) async {
  final l = currentAppLocalizations;
  final before = ref.read(profilesProvider).getProfile(profile.id);
  if (before == null) return false;
  final beforeDate = before.lastUpdateDate;
  final beforeInfo = before.subscriptionInfo;
  try {
    await ref.read(profilesActionProvider.notifier).updateProfile(profile);
  } catch (error) {
    commonPrint.log(
      'update subscription failed: $error',
      logLevel: LogLevel.warning,
    );
    dialogs.showBanner(l.updateFailed, level: BannerLevel.error);
    return false;
  }
  final after = ref.read(profilesProvider).getProfile(profile.id);
  if (after == null) return false;
  final updated =
      after.lastUpdateDate != beforeDate ||
      after.subscriptionInfo != beforeInfo;
  dialogs.showBanner(
    updated ? l.subscriptionUpdated : l.subscriptionNoChanges,
    level: updated ? BannerLevel.success : BannerLevel.info,
  );
  return updated;
}

Future<String> _readClipboardText() async {
  try {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    return data?.text ?? '';
  } catch (_) {
    return '';
  }
}

Future<void> showAddSubscriptionFlow(
  BuildContext context,
  WidgetRef ref, {
  bool replaceOld = true,
}) async {
  final choice = await showNestedSheet<_AddSubscriptionChoice>(
    context,
    builder: (_) => const _AddSubscriptionChoiceSheet(),
  );
  if (choice == null) return;

  final activeContext = context.mounted ? context : ref.context;
  if (!activeContext.mounted) return;

  switch (choice) {
    case _AddSubscriptionChoice.qrcode:
      String? url;
      if (system.isDesktop) {
        url = await globalState.safeRun<String?>(picker.pickerConfigQRCode);
      } else {
        url = await BaseNavigator.push<String>(activeContext, const ScanPage());
      }
      if (url != null && url.trim().isNotEmpty) {
        await activateLieNetSubscriptionUrl(ref, url, replaceOld: replaceOld);
      }
    case _AddSubscriptionChoice.url:
      final l = activeContext.appLocalizations;
      final enteredUrl = await dialogs.showCommonDialog<String>(
        context: activeContext,
        child: InputDialog(
          autovalidateMode: AutovalidateMode.onUnfocus,
          title: l.importFromURL,
          labelText: l.url,
          value: '',
          inputFormatters: TextInputLimits.limit(TextInputLimits.url),
          validator: (value) {
            final text = value?.trim() ?? '';
            if (text.isEmpty) {
              return l.emptyTip(l.url);
            }
            final extracted = extractLieNetUrl(text) ?? text;
            if (!isValidLieNetSubscriptionUrl(extracted)) {
              return l.notLieNetSubscription;
            }
            return null;
          },
        ),
      );
      if (enteredUrl != null && enteredUrl.trim().isNotEmpty) {
        await activateLieNetSubscriptionUrl(
          ref,
          enteredUrl,
          replaceOld: replaceOld,
        );
      }
  }
}

Future<void> handleSubscriptionTap(
  BuildContext context,
  WidgetRef ref, {
  bool replaceOld = true,
}) async {
  final clipboardText = await _readClipboardText();
  final detectedUrl = extractLieNetUrl(clipboardText);
  if (detectedUrl != null) {
    final success = await activateLieNetSubscriptionUrl(
      ref,
      detectedUrl,
      replaceOld: replaceOld,
      fromClipboard: true,
    );
    if (success) {
      return;
    }
  }

  final activeContext = context.mounted ? context : ref.context;
  if (!activeContext.mounted) return;
  await showAddSubscriptionFlow(activeContext, ref, replaceOld: replaceOld);
}

Future<String?> showPersonalAccountSheet(
  BuildContext context,
  Profile? profile,
) {
  return showNestedSheet<String>(
    context,
    builder: (_) => _PersonalAccountSheet(profile: profile),
  );
}

class _AddSubscriptionChoiceSheet extends StatelessWidget {
  const _AddSubscriptionChoiceSheet();

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final colorScheme = context.colorScheme;
    return Scaffold(
      title: l.addSubscription,
      body: ListView(
        shrinkWrap: true,
        padding: context.listInsets.page(
          top: context.contentTopPadding,
          bottom: 24 + context.bottomInset,
        ),
        children: [
          generateGroup([
            DecorationListItem(
              leading: GlyphIcon(AppGlyphs.qrCode, color: colorScheme.primary),
              title: Text(l.qrcode),
              subtitle: Text(l.qrcodeDesc),
              onPressed: () {
                context.safeNestedPop(_AddSubscriptionChoice.qrcode);
              },
            ),
            DecorationListItem(
              leading: GlyphIcon(
                AppGlyphs.cloudDownload,
                color: colorScheme.primary,
              ),
              title: Text(l.url),
              subtitle: Text(l.urlDesc),
              onPressed: () {
                context.safeNestedPop(_AddSubscriptionChoice.url);
              },
            ),
          ]),
        ],
      ),
    );
  }
}

class _PersonalAccountSheet extends ConsumerStatefulWidget {
  final Profile? profile;

  const _PersonalAccountSheet({this.profile});

  @override
  ConsumerState<_PersonalAccountSheet> createState() =>
      _PersonalAccountSheetState();
}

class _PersonalAccountSheetState extends ConsumerState<_PersonalAccountSheet> {
  bool _isUpdating = false;

  Future<void> _handleUpdate(Profile? profile) async {
    if (profile == null || _isUpdating) return;
    setState(() => _isUpdating = true);
    try {
      await updateLieNetProfile(ref, profile);
    } finally {
      if (mounted) {
        setState(() => _isUpdating = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentProfile = ref.watch(currentProfileProvider) ?? widget.profile;
    final l = context.appLocalizations;
    final colorScheme = context.colorScheme;
    if (!isLieNetSubscription(currentProfile)) {
      return _buildNoSubscription(context);
    }

    final info = currentProfile?.subscriptionInfo;
    final SubscriptionExpiryStatus expiryStatus = getSubscriptionExpiryStatus(
      currentProfile,
    );
    final isExpired = expiryStatus.isExpired;
    final userName = (currentProfile?.label.isNotEmpty == true)
        ? currentProfile!.label
        : 'LieNetwork';
    final total = info?.total ?? 0;
    final used = (info?.upload ?? 0) + (info?.download ?? 0);
    final progress = total > 0 ? (used / total).clamp(0.0, 1.0) : 0.0;
    final limitText = total > 0 ? total.traffic.show : l.unlimited;
    final usedText = used.traffic.show;
    final expireText = (info != null && info.expire > 0)
        ? DateTime.fromMillisecondsSinceEpoch(info.expire * 1000).show
        : l.noExpiration;
    final statusColor = isExpired ? colorScheme.error : colorScheme.success;
    final statusValue = isExpired ? l.statusExpired : l.statusActive;

    return Scaffold(
      title: l.personalAccount,
      body: ListView(
        shrinkWrap: true,
        padding: context.listInsets.page(
          top: context.contentTopPadding,
          bottom: 24 + context.bottomInset,
        ),
        children: [
          _buildAccountHeader(
            context,
            userName,
            statusValue,
            statusColor,
            isExpired,
          ),
          const SizedBox(height: 20),
          _buildAccountGroup(
            context,
            userName,
            statusValue,
            limitText,
            usedText,
            expireText,
            statusColor,
          ),
          if (total > 0) ...[
            const SizedBox(height: 16),
            _buildUsageProgress(
              context,
              progress,
              isExpired ? colorScheme.error : statusColor,
              usedText,
              limitText,
            ),
          ],
          if (expiryStatus.isExpiringSoon || expiryStatus.isExpired) ...[
            const SizedBox(height: 14),
            _buildExpiryWarning(
              context,
              expiryStatus.dynamicWarningText,
              isExpired,
            ),
          ],
          const SizedBox(height: 20),
          _buildRenewButton(context, currentProfile),
          const SizedBox(height: 10),
          _buildUpdateButton(context, currentProfile),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () => context.safeNestedPop('change'),
            icon: const GlyphIcon(AppGlyphs.swap),
            label: Text(l.changeSubscription),
          ),
        ],
      ),
    );
  }

  Widget _buildNoSubscription(BuildContext context) {
    final l = context.appLocalizations;
    final colorScheme = context.colorScheme;
    return Scaffold(
      title: l.personalAccount,
      body: ListView(
        shrinkWrap: true,
        padding: context.listInsets.page(
          top: context.contentTopPadding,
          bottom: 24 + context.bottomInset,
        ),
        children: [
          DecoratedBox(
            decoration: ShapeDecoration(
              color: context.raisedSurfaceLevel.colorOf(colorScheme),
              shape: AppShape.lg,
            ),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: ShapeDecoration(
                      color: colorScheme.primary.withValues(alpha: 0.15),
                      shape: AppShape.circle,
                    ),
                    child: GlyphIcon(
                      AppGlyphs.key,
                      size: 32,
                      color: colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    l.noSubscriptionFound,
                    textAlign: TextAlign.center,
                    style: AppTextStyle.headline.of(context, emphasized: true),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    l.subscriptionFromClipboardHint,
                    textAlign: TextAlign.center,
                    style: AppTextStyle.footnote
                        .of(context)
                        .copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: () => context.safeNestedPop('add'),
            icon: const GlyphIcon(AppGlyphs.paste, fill: 1),
            label: Text(l.tapToInsertSubscription),
          ),
        ],
      ),
    );
  }

  Widget _buildAccountHeader(
    BuildContext context,
    String userName,
    String statusValue,
    Color statusColor,
    bool isExpired,
  ) {
    final l = context.appLocalizations;
    final colorScheme = context.colorScheme;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: context.raisedSurfaceLevel.colorOf(colorScheme),
        shape: AppShape.lg,
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: ShapeDecoration(
                color: statusColor.withValues(alpha: 0.15),
                shape: AppShape.md,
              ),
              child: GlyphIcon(
                isExpired ? AppGlyphs.warning : AppGlyphs.account,
                size: 24,
                color: statusColor,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    userName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.headline.of(context, emphasized: true),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    statusValue,
                    style: AppTextStyle.footnote
                        .of(context, emphasized: true)
                        .copyWith(color: statusColor),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: ShapeDecoration(
                color: statusColor.withValues(alpha: 0.15),
                shape: AppShape.full,
              ),
              child: Text(
                l.userProfileHeader,
                style: AppTextStyle.caption2
                    .of(context, emphasized: true)
                    .copyWith(color: statusColor),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAccountGroup(
    BuildContext context,
    String userName,
    String statusValue,
    String limitText,
    String usedText,
    String expireText,
    Color statusColor,
  ) {
    final l = context.appLocalizations;
    final colorScheme = context.colorScheme;
    return generateGroup([
      DecorationListItem(
        title: Text(l.accountUsername),
        trailing: Text(
          userName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyle.subheadline
              .of(context, emphasized: true)
              .copyWith(color: colorScheme.onSurface),
        ),
      ),
      DecorationListItem(
        title: Text(l.accountStatus),
        trailing: Text(
          statusValue,
          style: AppTextStyle.subheadline
              .of(context, emphasized: true)
              .copyWith(color: statusColor),
        ),
      ),
      DecorationListItem(
        title: Text(l.dataLimit),
        trailing: Text(
          limitText,
          style: AppTextStyle.subheadline
              .of(context, emphasized: true)
              .toTabular
              .copyWith(color: colorScheme.onSurface),
        ),
      ),
      DecorationListItem(
        title: Text(l.dataUsed),
        trailing: Text(
          usedText,
          style: AppTextStyle.subheadline
              .of(context, emphasized: true)
              .toTabular
              .copyWith(color: colorScheme.onSurface),
        ),
      ),
      DecorationListItem(
        title: Text(l.expirationDate),
        trailing: Text(
          expireText,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyle.subheadline
              .of(context, emphasized: true)
              .copyWith(color: colorScheme.onSurface),
        ),
      ),
    ]);
  }

  Widget _buildUsageProgress(
    BuildContext context,
    double progress,
    Color color,
    String usedText,
    String limitText,
  ) {
    final colorScheme = context.colorScheme;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: context.listInsets.leading),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _ProgressBar(value: progress, color: color),
          const SizedBox(height: 6),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Text(
              '$usedText / $limitText',
              style: AppTextStyle.caption1
                  .of(context, emphasized: true)
                  .toTabular
                  .copyWith(color: colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExpiryWarning(
    BuildContext context,
    String warningText,
    bool isExpired,
  ) {
    final colorScheme = context.colorScheme;
    final warningColor = isExpired ? colorScheme.error : colorScheme.warning;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: warningColor.withValues(alpha: 0.12),
        shape: AppShape.md,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            GlyphIcon(
              isExpired ? AppGlyphs.warning : AppGlyphs.clock,
              size: 18,
              color: warningColor,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                warningText,
                style: AppTextStyle.footnote
                    .of(context, emphasized: true)
                    .copyWith(color: warningColor),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRenewButton(BuildContext context, Profile? currentProfile) {
    final l = context.appLocalizations;
    return FilledButton.icon(
      onPressed: () {
        showLiePaymentDialog(
          context,
          currentProfile: currentProfile,
          isRenewal: true,
        );
      },
      icon: const GlyphIcon(AppGlyphs.bolt, fill: 1),
      label: Text(l.renewSubscription),
    );
  }

  Widget _buildUpdateButton(BuildContext context, Profile? currentProfile) {
    final l = context.appLocalizations;
    final colorScheme = context.colorScheme;
    return OutlinedButton.icon(
      onPressed: _isUpdating ? null : () => _handleUpdate(currentProfile),
      icon: _isUpdating
          ? SizedBox.square(
              dimension: 18,
              child: ActivityIndicator(size: 18, color: colorScheme.primary),
            )
          : const GlyphIcon(AppGlyphs.refresh),
      label: Text(l.updateSubscription),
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
        height: 6,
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
