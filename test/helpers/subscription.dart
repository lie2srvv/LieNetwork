import 'package:fl_clash/common/subscription.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:riverpod/misc.dart' show Override;

const activeLieNetSubscriptionUrl =
    'https://liesub.link/api/v1/client/subscribe?token=test';

/// A profile that passes [hasActiveLieNetSubscription].
Profile activeLieNetProfile({
  int id = 42,
  String label = 'LieNetwork',
  String url = activeLieNetSubscriptionUrl,
}) {
  return Profile(
    id: id,
    type: ProfileType.url,
    label: label,
    url: url,
    autoUpdateDuration: Duration.zero,
    subscriptionInfo: SubscriptionInfo(
      expire: DateTime.utc(2099).millisecondsSinceEpoch ~/ 1000,
    ),
  );
}

/// Overrides the subscription lock gate for tests of the unlocked app.
Override activeSubscriptionOverride() =>
    hasActiveSubscriptionProvider.overrideWithValue(true);
