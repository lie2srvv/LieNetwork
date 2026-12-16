import 'package:fl_clash/enum/enum.dart';
import 'package:flutter/widgets.dart';

import 'flow_layout.dart';
import 'layout.dart';

/// The dashboard cards, in one column as tall as each card's content or in two
/// fixed rows.
class DashboardFlow extends StatelessWidget {
  const DashboardFlow({
    super.key,
    required this.widgets,
    required this.twoColumns,
    required this.gap,
    required this.cardBuilder,
  });

  final List<DashboardWidget> widgets;
  final bool twoColumns;
  final double gap;

  /// The card under a key that lasts, so it keeps its state.
  final Widget Function(DashboardWidget widget) cardBuilder;

  @override
  Widget build(BuildContext context) {
    return DashboardFlowLayout(
      twoColumns: twoColumns,
      gap: gap,
      rowHeights: twoColumns ? DashboardRowHeights.of(context) : null,
      children: [
        for (final card in widgets)
          DashboardFlowChild(
            key: ValueKey(card),
            card: card,
            child: cardBuilder(card),
          ),
      ],
    );
  }
}
