import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

import 'server_status_view.dart';

Future<void> showServerStatusSheet(BuildContext context) {
  return showNestedSheet<void>(
    context,
    builder: (_) => const _ServerStatusSheet(),
  );
}

/// Sheet entry point around [ServerStatusView], which supplies its own
/// [Scaffold] header and scrolling list.
class _ServerStatusSheet extends StatelessWidget {
  const _ServerStatusSheet();

  @override
  Widget build(BuildContext context) {
    return const ServerStatusView();
  }
}
