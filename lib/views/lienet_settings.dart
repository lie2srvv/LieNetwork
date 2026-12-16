import 'package:fl_clash/manager/app_update_manager.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/manager/streak_manager.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class LieNetSettingsView extends ConsumerWidget {
  const LieNetSettingsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final filledPrefixIcons = ListLeadingStyle.maybeOf(context)?.toneOf != null;
    final badgeRowHeight = filledPrefixIcons
        ? null
        : MeasureScope.of(
            context,
          ).listTwoLineRowHeight(ListTextScope.of(context));
    return Scaffold(
      title: l.lieNetSettings,
      body: ListView(
        padding: context.listInsets.page().copyWith(
          top: context.contentTopPadding,
          bottom: 32 + context.bottomInset,
        ),
        children: [
          _buildHeader(context, globalState.packageInfo.version),
          const SizedBox(height: 8),
          _buildStreakSection(context, filledPrefixIcons, badgeRowHeight),
          _buildUpdateSection(context, filledPrefixIcons, badgeRowHeight),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context, String version) {
    final l = context.appLocalizations;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        children: [
          ClipOval(
            child: Image.asset(
              'assets/images/lienet_logo.png',
              width: 72,
              height: 72,
              fit: BoxFit.cover,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            appName,
            style: AppTextStyle.title2.of(context, emphasized: true),
          ),
          const SizedBox(height: 4),
          Text(
            installedVersionLabel(version),
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: context.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          Text(
            l.lieNetSettingsDesc,
            textAlign: TextAlign.center,
            style: AppTextStyle.subheadline
                .of(context)
                .copyWith(color: context.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _buildLeading(BuildContext context, Glyph glyph, bool filled) {
    if (filled) return GlyphIcon(glyph);
    final colorScheme = context.colorScheme;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: context.raisedSurfaceLevel.colorOf(colorScheme),
        shape: AppShape.md,
      ),
      child: SizedBox.square(
        dimension: 40,
        child: Center(
          child: GlyphIcon(
            glyph,
            size: 20,
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  Widget _buildStreakSection(
    BuildContext context,
    bool filledPrefixIcons,
    double? badgeRowHeight,
  ) {
    final l = context.appLocalizations;
    return generateSection(
      title: l.streakFlameTitle,
      items: [
        ValueListenableBuilder<StreakState>(
          valueListenable: StreakManager.instance.streakNotifier,
          builder: (context, state, _) {
            return ListItem(
              leading: _buildLeading(
                context,
                AppGlyphs.star,
                filledPrefixIcons,
              ),
              title: Text(l.streakDaysCount(state.count)),
              subtitle: Text(
                state.isActiveToday
                    ? l.streakActiveToday
                    : l.streakInactiveToday,
              ),
              minTileHeight: badgeRowHeight,
            );
          },
        ),
      ],
    );
  }

  Widget _buildUpdateSection(
    BuildContext context,
    bool filledPrefixIcons,
    double? badgeRowHeight,
  ) {
    final l = context.appLocalizations;
    return generateSection(
      title: l.update,
      items: [
        ConfigToggleItem(
          leading: _buildLeading(
            context,
            AppGlyphs.autoCheckUpdate,
            filledPrefixIcons,
          ),
          minHeight: badgeRowHeight,
          title: (l) => l.autoCheckUpdate,
          selector: appSettingProvider.select((state) => state.autoCheckUpdate),
          onChanged: (ref, value) => ref
              .read(appSettingProvider.notifier)
              .update((state) => state.copyWith(autoCheckUpdate: value)),
        ),
        ConfigOptionsItem<UpdateChannel>(
          leading: _buildLeading(
            context,
            AppGlyphs.updateChannel,
            filledPrefixIcons,
          ),
          minHeight: badgeRowHeight,
          title: (l) => l.updateChannel,
          options: UpdateChannel.values,
          textBuilder: (channel) => channel.label,
          selector: appSettingProvider.select((state) => state.updateChannel),
          onChanged: (ref, value) => ref
              .read(appSettingProvider.notifier)
              .update((state) => state.copyWith(updateChannel: value)),
        ),
        ListItem(
          leading: _buildLeading(context, AppGlyphs.sync, filledPrefixIcons),
          title: Text(l.checkUpdates),
          subtitle: Text(l.checkUpdatesDesc),
          minTileHeight: badgeRowHeight,
          onTap: () {
            AppUpdateManager.manualCheckUpdate(context);
          },
        ),
      ],
    );
  }
}
