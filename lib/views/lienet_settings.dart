import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

String _getTypeLabel(BuildContext context, int type) {
  final l = context.appLocalizations;
  return switch (type) {
    0 => l.liveNotificationTypeUsername,
    1 => l.liveNotificationTypeTraffic,
    2 => l.liveNotificationTypeSpeed,
    3 => l.liveNotificationTypeSpeedDown,
    4 => l.liveNotificationTypeSpeedUp,
    5 => l.liveNotificationTypeServer,
    6 => l.liveNotificationTypePing,
    7 => l.liveNotificationTypeCustom,
    8 => l.liveNotificationTypeStreak,
    _ => l.liveNotificationTypeUsername,
  };
}

class LieNetSettingsView extends ConsumerWidget {
  const LieNetSettingsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notificationCard = ref.watch(
      appSettingProvider.select((state) => state.notificationCard),
    );
    final liveNotification = ref.watch(
      appSettingProvider.select((state) => state.liveNotification),
    );
    final liveNotificationType = ref.watch(
      appSettingProvider.select((state) => state.liveNotificationType),
    );
    final liveNotificationCustomText = ref.watch(
      appSettingProvider.select((state) => state.liveNotificationCustomText),
    );

    final items = <Widget>[
      if (system.isAndroid) ...[
        ListItem.toggle(
          title: Text(context.appLocalizations.notificationCard),
          subtitle: Text(context.appLocalizations.notificationCardDesc),
          value: notificationCard,
          onChanged: (value) {
            ref
                .read(appSettingProvider.notifier)
                .update((state) => state.copyWith(notificationCard: value));
          },
        ),
        ListItem.toggle(
          title: Text(context.appLocalizations.liveNotification),
          subtitle: Text(context.appLocalizations.liveNotificationDesc),
          value: liveNotification,
          onChanged: (value) {
            if (value) {
              unawaited(
                ref
                    .read(systemActionProvider.notifier)
                    .requestNotificationsPermission(),
              );
            }
            ref
                .read(appSettingProvider.notifier)
                .update((state) => state.copyWith(liveNotification: value));
          },
        ),
        if (liveNotification) ...[
          ListItem<int>.options(
            leading: const GlyphIcon(AppGlyphs.sliders),
            title: Text(context.appLocalizations.liveNotificationType),
            subtitle: Text(_getTypeLabel(context, liveNotificationType)),
            options: const [0, 1, 2, 3, 4, 5, 6, 7, 8],
            value: liveNotificationType,
            textBuilder: (type) => _getTypeLabel(context, type),
            onChanged: (val) {
              ref
                  .read(appSettingProvider.notifier)
                  .update((state) => state.copyWith(liveNotificationType: val));
            },
          ),
          if (liveNotificationType == 7)
            ListItem.input(
              leading: const GlyphIcon(AppGlyphs.edit),
              title: Text(context.appLocalizations.liveNotificationCustomText),
              subtitle: Text(
                liveNotificationCustomText.isEmpty
                    ? 'LieNetwork'
                    : liveNotificationCustomText,
              ),
              dialogTitle: context.appLocalizations.liveNotificationCustomText,
              value: liveNotificationCustomText,
              onChanged: (value) {
                if (value != null) {
                  ref
                      .read(appSettingProvider.notifier)
                      .update(
                        (state) => state.copyWith(
                          liveNotificationCustomText: value.trim(),
                        ),
                      );
                }
              },
            ),
        ],
      ],
    ];

    return BaseScaffold(
      title: context.appLocalizations.lieNetSettings,
      body: ListView(
        padding: context.listInsets.page().copyWith(
          top: context.contentTopPadding,
          bottom: 20 + context.bottomInset,
        ),
        children: [generateSection(items: items)],
      ),
    );
  }
}
