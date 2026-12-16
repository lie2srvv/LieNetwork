import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/scan.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/widgets/personal_account_modal.dart';
import 'package:fl_clash/views/payment/lie_payment_sheet.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

class SubscriptionLockView extends ConsumerStatefulWidget {
  const SubscriptionLockView({super.key});

  @override
  ConsumerState<SubscriptionLockView> createState() =>
      _SubscriptionLockViewState();
}

class _SubscriptionLockViewState extends ConsumerState<SubscriptionLockView>
    with WidgetsBindingObserver {
  final TextEditingController _urlController = TextEditingController();
  String? _lastAttemptedClipboard;
  bool _isProcessing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _disconnectIfRunning();
      unawaited(_checkClipboard(isAuto: true));
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _urlController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_checkClipboard(isAuto: true));
    }
  }

  void _disconnectIfRunning() {
    final coreStatus = ref.read(coreStatusProvider);
    if (coreStatus != CoreStatus.disconnected) {
      unawaited(ref.read(setupActionProvider.notifier).setRunning(false));
    }
  }

  Future<String> _readClipboard() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      return data?.text?.trim() ?? '';
    } catch (_) {
      return '';
    }
  }

  Future<void> _checkClipboard({bool isAuto = false}) async {
    if (_isProcessing || !mounted) return;
    final clipboardText = await _readClipboard();
    if (clipboardText.isEmpty) return;
    final detectedUrl = extractLieNetUrl(clipboardText);
    if (detectedUrl == null) return;

    if (_urlController.text.trim().isEmpty) {
      _urlController.text = detectedUrl;
    }
    if (isAuto && detectedUrl == _lastAttemptedClipboard) {
      return;
    }
    _lastAttemptedClipboard = detectedUrl;
    await _activateUrl(detectedUrl, fromClipboard: true);
  }

  Future<bool> _performActivation(
    String rawInput, {
    required bool fromClipboard,
  }) async {
    final l = currentAppLocalizations;
    final extracted = extractLieNetUrl(rawInput) ?? rawInput.trim();
    if (extracted.isEmpty || !isValidLieNetSubscriptionUrl(extracted)) {
      dialogs.showBanner(l.notLieNetSubscription, level: BannerLevel.error);
      return false;
    }
    _lastAttemptedClipboard = extracted;
    return activateLieNetSubscriptionUrl(
      ref,
      extracted,
      replaceOld: true,
      fromClipboard: fromClipboard,
    );
  }

  Future<void> _activateUrl(
    String rawInput, {
    bool fromClipboard = false,
  }) async {
    if (_isProcessing || !mounted) return;
    setState(() => _isProcessing = true);
    try {
      await _performActivation(rawInput, fromClipboard: fromClipboard);
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
      }
    }
  }

  Future<void> _handleActivate() async {
    final text = _urlController.text.trim();
    if (text.isEmpty) {
      dialogs.showBanner(
        currentAppLocalizations.subscriptionInvalidOrEmpty,
        level: BannerLevel.error,
      );
      return;
    }
    await _activateUrl(text);
  }

  Future<void> _handlePaste() async {
    if (_isProcessing || !mounted) return;
    final clipboardText = await _readClipboard();
    final detectedUrl = extractLieNetUrl(clipboardText);
    if (detectedUrl == null) {
      if (mounted) {
        dialogs.showBanner(
          currentAppLocalizations.notLieNetSubscription,
          level: BannerLevel.error,
        );
      }
      return;
    }
    _urlController.text = detectedUrl;
    await _activateUrl(detectedUrl, fromClipboard: true);
  }

  Future<void> _handleQrTap() async {
    if (_isProcessing || !mounted) return;
    setState(() => _isProcessing = true);
    try {
      String? url;
      if (system.isDesktop) {
        url = await globalState.safeRun<String?>(picker.pickerConfigQRCode);
      } else if (mounted) {
        url = await BaseNavigator.push<String>(context, const ScanPage());
      }
      if (url != null && url.trim().isNotEmpty && mounted) {
        final extracted = extractLieNetUrl(url) ?? url.trim();
        _urlController.text = extracted;
        await _performActivation(url, fromClipboard: false);
      }
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
      }
    }
  }

  Future<void> _handleRefreshExisting(Profile profile) async {
    if (_isProcessing || !mounted) return;
    setState(() => _isProcessing = true);
    try {
      await updateLieNetProfile(ref, profile);
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
      }
    }
  }

  Future<void> _showLanguageSelector() async {
    final selected = await showNestedSheet<String>(
      context,
      builder: (sheetContext) {
        final currentSetting = ref.read(
          appSettingProvider.select((state) => state.locale),
        );
        final currentLocale = getLocaleForString(currentSetting);
        final l = sheetContext.appLocalizations;
        return Scaffold(
          title: l.language,
          body: ListView(
            shrinkWrap: true,
            padding: sheetContext.listInsets.page(
              top: sheetContext.contentTopPadding,
              bottom: 24 + sheetContext.bottomInset,
            ),
            children: [
              generateGroup([
                for (final locale in <Locale?>[
                  null,
                  ...AppLocalizations.supportedLocales,
                ])
                  DecorationListItem(
                    title: Text(locale?.label ?? l.defaultText),
                    trailing:
                        (locale == null
                            ? currentLocale == null
                            : currentLocale?.toString() == locale.toString())
                        ? GlyphIcon(
                            AppGlyphs.check,
                            color: sheetContext.colorScheme.primary,
                          )
                        : null,
                    onPressed: () {
                      sheetContext.safeNestedPop(locale?.toString() ?? '');
                    },
                  ),
              ]),
            ],
          ),
        );
      },
    );
    if (selected == null) return;
    ref
        .read(appSettingProvider.notifier)
        .update(
          (state) => state.copyWith(locale: selected.isEmpty ? null : selected),
        );
  }

  Future<void> _openTelegramBot() async {
    final uri = Uri.parse('https://t.me/liesubbot');
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final l = context.appLocalizations;
    final currentProfile = ref.watch(currentProfileProvider);
    final isExpired = isSubscriptionExpired(currentProfile);
    final expire = currentProfile?.subscriptionInfo?.expire ?? 0;
    final String? expireText = isExpired && expire > 0
        ? DateTime.fromMillisecondsSinceEpoch(expire * 1000).show
        : null;
    final accentColor = isExpired ? colorScheme.warning : colorScheme.success;
    final badgeText = (isExpired ? l.subExpiredTitle : l.subscriptionRequired)
        .toUpperCase();
    final subtitle = isExpired
        ? (expireText != null
              ? '${l.subscriptionExpiredDesc}\n(${l.expirationDate}: $expireText)'
              : l.subscriptionExpiredDesc)
        : l.subscriptionRequiredDesc;

    return Scaffold(
      title: appName,
      iconActions: [
        IconButtonData(
          glyph: AppGlyphs.language,
          tooltip: l.language,
          onPressed: () => _showLanguageSelector(),
        ),
      ],
      body: Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            24,
            context.contentTopPadding + 8,
            24,
            24 + context.bottomInset,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHeroIcon(colorScheme, accentColor, isExpired),
                const SizedBox(height: 24),
                _buildBadge(context, accentColor, badgeText),
                const SizedBox(height: 14),
                _buildTitle(context, isExpired, colorScheme),
                const SizedBox(height: 8),
                _buildSubtitle(context, subtitle, colorScheme),
                const SizedBox(height: 28),
                _buildUrlCard(context, isExpired, currentProfile),
                const SizedBox(height: 16),
                _buildPrimaryAction(context, isExpired, currentProfile),
                const SizedBox(height: 8),
                _buildTelegramButton(context),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeroIcon(
    ColorScheme colorScheme,
    Color accentColor,
    bool isExpired,
  ) {
    return Center(
      child: Container(
        width: 100,
        height: 100,
        decoration: ShapeDecoration(
          color: accentColor.withValues(alpha: 0.12),
          shape: AppShape.all(AppCorner.xxl).copyWith(
            side: BorderSide(
              color: accentColor.withValues(alpha: 0.35),
              width: 1.5,
            ),
          ),
          shadows: [
            BoxShadow(
              color: accentColor.withValues(alpha: 0.2),
              blurRadius: 28,
              spreadRadius: 2,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Center(
          child: GlyphIcon(
            isExpired ? AppGlyphs.warning : AppGlyphs.key,
            size: 44,
            color: accentColor,
          ),
        ),
      ),
    );
  }

  Widget _buildBadge(
    BuildContext context,
    Color accentColor,
    String badgeText,
  ) {
    return Center(
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: accentColor.withValues(alpha: 0.15),
          shape: AppShape.full.copyWith(
            side: BorderSide(color: accentColor.withValues(alpha: 0.3)),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Text(
            '// $badgeText',
            style: AppTextStyle.caption2
                .of(context, emphasized: true)
                .copyWith(color: accentColor, letterSpacing: 1.4),
          ),
        ),
      ),
    );
  }

  Widget _buildTitle(
    BuildContext context,
    bool isExpired,
    ColorScheme colorScheme,
  ) {
    final l = context.appLocalizations;
    return Text(
      isExpired ? l.subscriptionInactive : appName,
      textAlign: TextAlign.center,
      style: AppTextStyle.title1
          .of(context, emphasized: true)
          .copyWith(color: colorScheme.onSurface),
    );
  }

  Widget _buildSubtitle(
    BuildContext context,
    String subtitle,
    ColorScheme colorScheme,
  ) {
    return Text(
      subtitle,
      textAlign: TextAlign.center,
      style: AppTextStyle.footnote
          .of(context)
          .copyWith(color: colorScheme.onSurfaceVariant, height: 1.45),
    );
  }

  Widget _buildUrlCard(
    BuildContext context,
    bool isExpired,
    Profile? currentProfile,
  ) {
    final l = context.appLocalizations;
    final colorScheme = context.colorScheme;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: context.raisedSurfaceLevel.colorOf(colorScheme),
        shape: AppShape.xl,
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FilledInputTheme(
              borderRadius: AppRadius.lg,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 13,
              ),
              child: TextField(
                controller: _urlController,
                enabled: !_isProcessing,
                keyboardType: TextInputType.url,
                autocorrect: false,
                inputFormatters: TextInputLimits.limit(TextInputLimits.url),
                textInputAction: TextInputAction.go,
                onSubmitted: (_) => _handleActivate(),
                decoration: InputDecoration(
                  hintText: l.enterSubscriptionUrl,
                  prefixIcon: GlyphIcon(
                    AppGlyphs.link,
                    size: 20,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _isProcessing ? null : _handleActivate,
              icon: _isProcessing
                  ? SizedBox.square(
                      dimension: 18,
                      child: ActivityIndicator(
                        size: 18,
                        color: colorScheme.onPrimary,
                      ),
                    )
                  : const GlyphIcon(AppGlyphs.bolt, fill: 1),
              label: Text(l.importFromURL),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _isProcessing ? null : _handlePaste,
                    icon: const GlyphIcon(AppGlyphs.paste),
                    label: Text(l.paste),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _isProcessing ? null : _handleQrTap,
                    icon: const GlyphIcon(AppGlyphs.qrCode),
                    label: Text(l.scanQrCode),
                  ),
                ),
              ],
            ),
            if (isExpired && currentProfile != null) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _isProcessing
                    ? null
                    : () => _handleRefreshExisting(currentProfile),
                icon: const GlyphIcon(AppGlyphs.refresh),
                label: Text(l.checkUpdateStatus),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPrimaryAction(
    BuildContext context,
    bool isExpired,
    Profile? currentProfile,
  ) {
    final l = context.appLocalizations;
    final colorScheme = context.colorScheme;
    return FilledButton.icon(
      onPressed: _isProcessing
          ? null
          : () {
              showLiePaymentDialog(
                context,
                currentProfile: currentProfile,
                isRenewal: isExpired,
              );
            },
      style: ButtonStyle.from(
        backgroundColor: isExpired
            ? colorScheme.warningFill
            : colorScheme.successFill,
        foregroundColor: isExpired
            ? colorScheme.onWarningFill
            : colorScheme.onSuccessFill,
      ),
      icon: const GlyphIcon(AppGlyphs.bolt, fill: 1),
      label: Text(isExpired ? l.renewSubscription : l.addSubscription),
    );
  }

  Widget _buildTelegramButton(BuildContext context) {
    final l = context.appLocalizations;
    return TextButton.icon(
      onPressed: _openTelegramBot,
      icon: const GlyphIcon(AppGlyphs.send, size: 18),
      label: Text('${l.buyInTelegram} (@liesubbot)'),
    );
  }
}
