import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';

const List<DashboardWidget> defaultDashboardWidgets = [
  DashboardWidget.currentOutbound,
  DashboardWidget.networkSpeed,
  DashboardWidget.subscriptionStatus,
  DashboardWidget.serverStatus,
  DashboardWidget.profiles,
  DashboardWidget.intranetIp,
  DashboardWidget.vpnButton,
  DashboardWidget.networkTakeover,
  DashboardWidget.proxyGroups,
  DashboardWidget.connectionStats,
];

/// A phone starts without the VPN switch and the diagnostic cards, which stay
/// addable.
const List<DashboardWidget> androidDefaultDashboardWidgets = [
  DashboardWidget.currentOutbound,
  DashboardWidget.networkSpeed,
  DashboardWidget.subscriptionStatus,
  DashboardWidget.serverStatus,
  DashboardWidget.profiles,
  DashboardWidget.intranetIp,
  DashboardWidget.proxyGroups,
];

/// The field default keeps the shared list because it must be const.
final List<DashboardWidget> platformDefaultDashboardWidgets = system.isAndroid
    ? androidDefaultDashboardWidgets
    : defaultDashboardWidgets;

const _legacyDefaultDashboardWidgets = {
  'networkSpeed',
  'systemProxyButton',
  'tunButton',
  'outboundMode',
  'networkDetection',
  'trafficUsage',
  'intranetIp',
};

/// The run time has no replacement: it moved onto the current outbound card,
/// as did the outbound IP, whose card became the intranet one.
const _legacyDashboardWidgets = {
  'networkDetection': DashboardWidget.intranetIp,
  'systemProxyButton': DashboardWidget.networkTakeover,
  'tunButton': DashboardWidget.networkTakeover,
  'connections': DashboardWidget.connectionStats,
  'requests': DashboardWidget.connectionStats,
  'dnsQueries': DashboardWidget.connectionStats,
  'trafficUsage': DashboardWidget.networkSpeed,
};

const _retiredDashboardWidgets = {
  'runTime',
  'overrideDnsButton',
  'overrideNtpButton',
  'serviceStatus',
  'memoryInfo',
  'usageToday',
};

/// The four LieNet cards every dashboard keeps, in this order.
const List<DashboardWidget> dashboardSlotWidgets = [
  DashboardWidget.subscriptionStatus,
  DashboardWidget.serverStatus,
  DashboardWidget.profiles,
  DashboardWidget.intranetIp,
];

const dashboardSlotCount = 4;

const List<DashboardWidget> defaultDashboardSlots = dashboardSlotWidgets;

const _removedDashboardWidgets = {
  DashboardWidget.serviceStatus,
  DashboardWidget.memoryInfo,
  DashboardWidget.usageToday,
};

/// The four column grid has no hole to leave, so [dashboardSlotWidgets] fill it.
List<DashboardWidget> dashboardSlotsFromJson(List<dynamic>? dashboardSlots) {
  return [...dashboardSlotWidgets];
}

List<DashboardWidget> _withFixedDashboardWidgets(
  Iterable<DashboardWidget> widgets,
) {
  final result = <DashboardWidget>[];
  final seen = <DashboardWidget>{};
  var inserted = false;
  for (final widget in widgets) {
    if (widget == DashboardWidget.outboundMode ||
        _removedDashboardWidgets.contains(widget)) {
      continue;
    }
    if (dashboardSlotWidgets.contains(widget)) {
      if (!inserted) {
        result.addAll(dashboardSlotWidgets);
        seen.addAll(dashboardSlotWidgets);
        inserted = true;
      }
      continue;
    }
    if (seen.add(widget)) {
      result.add(widget);
    }
  }
  if (!inserted) {
    var at = 0;
    while (at < result.length &&
        (result[at] == DashboardWidget.currentOutbound ||
            result[at] == DashboardWidget.networkSpeed)) {
      at++;
    }
    result.insertAll(at, dashboardSlotWidgets);
  }
  return result;
}

/// Keeps the four LieNet cards present and in order whatever list is saved or
/// updated.
List<DashboardWidget> normalizeDashboardWidgets(
  List<DashboardWidget> widgets,
) => _withFixedDashboardWidgets(widgets);

/// The current outbound card cannot be removed: a list without it predates it.
/// The outbound mode card is hidden: it is dropped from saved lists so the
/// forced Rule mode cannot be switched from the dashboard.
List<DashboardWidget> dashboardWidgetsFromJson(
  List<dynamic>? dashboardWidgets,
) {
  if (dashboardWidgets == null) {
    return platformDefaultDashboardWidgets;
  }
  final byName = DashboardWidget.values.asNameMap();
  final names = <String>[
    for (final name in dashboardWidgets)
      if (name is String) name,
  ];
  List<DashboardWidget> mapNames(Iterable<String> source) {
    final result = <DashboardWidget>[];
    final seen = <DashboardWidget>{};
    for (final name in source) {
      final mapped = _legacyDashboardWidgets[name] ?? byName[name];
      if (mapped == null ||
          mapped == DashboardWidget.outboundMode ||
          _removedDashboardWidgets.contains(mapped) ||
          !seen.add(mapped)) {
        continue;
      }
      result.add(mapped);
    }
    return result;
  }

  List<DashboardWidget> withCurrentOutbound(List<DashboardWidget> kept) {
    return _withFixedDashboardWidgets([
      DashboardWidget.currentOutbound,
      for (final widget in kept)
        if (widget != DashboardWidget.currentOutbound) widget,
    ]);
  }

  if (names.contains(DashboardWidget.currentOutbound.name)) {
    final kept = mapNames(names);
    if (kept.isEmpty) {
      return platformDefaultDashboardWidgets;
    }
    return withCurrentOutbound(kept);
  }
  final legacyNames = {
    for (final name in names)
      name == 'outboundModeV2' ? DashboardWidget.outboundMode.name : name,
  };
  if (legacyNames.length == _legacyDefaultDashboardWidgets.length &&
      legacyNames.containsAll(_legacyDefaultDashboardWidgets)) {
    return platformDefaultDashboardWidgets;
  }
  final kept = mapNames(names);
  if (kept.isEmpty && !names.every(_retiredDashboardWidgets.contains)) {
    return platformDefaultDashboardWidgets;
  }
  return withCurrentOutbound(kept);
}

