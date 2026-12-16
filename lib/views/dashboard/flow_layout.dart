import 'package:fl_clash/enum/enum.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'grid.dart';
import 'layout.dart';

class _ParentData extends ContainerBoxParentData<RenderBox> {
  DashboardWidget? card;
  Rect target = Rect.zero;
}

class DashboardFlowChild extends ParentDataWidget<_ParentData> {
  const DashboardFlowChild({
    super.key,
    required this.card,
    required super.child,
  });

  final DashboardWidget card;

  @override
  void applyParentData(RenderObject renderObject) {
    final data = renderObject.parentData! as _ParentData;
    if (data.card != card) {
      data.card = card;
      renderObject.parent?.markNeedsLayout();
    }
  }

  @override
  Type get debugTypicalAncestorWidgetClass => DashboardFlowLayout;
}

double dashboardFlowBoxHeight(
  DashboardWidget card,
  DashboardRowHeights heights,
) => card.gridRowHeight(heights);

class DashboardFlowLayout extends MultiChildRenderObjectWidget {
  const DashboardFlowLayout({
    super.key,
    required this.twoColumns,
    required this.gap,
    required this.rowHeights,
    required super.children,
  });

  final bool twoColumns;
  final double gap;

  /// The heights of the grid's rows, or null for cards as tall as they are.
  final DashboardRowHeights? rowHeights;

  @override
  RenderDashboardFlow createRenderObject(BuildContext context) {
    final flow = RenderDashboardFlow();
    updateRenderObject(context, flow);
    return flow;
  }

  @override
  void updateRenderObject(
    BuildContext context,
    RenderDashboardFlow renderObject,
  ) {
    renderObject
      ..twoColumns = twoColumns
      ..gap = gap
      ..rowHeights = rowHeights
      ..textDirection = Directionality.of(context)
      ..markNeedsLayout();
  }
}

/// Lays the cards out by [dashboardFlowLayout].
class RenderDashboardFlow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _ParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _ParentData> {
  var twoColumns = false;
  var gap = 0.0;
  DashboardRowHeights? rowHeights;
  var textDirection = TextDirection.ltr;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _ParentData) {
      child.parentData = _ParentData();
    }
  }

  _ParentData _dataOf(RenderBox child) => child.parentData! as _ParentData;

  /// A rect measured from the start edge as one measured from the left.
  Rect visual(Rect rect) => textDirection == TextDirection.rtl
      ? Rect.fromLTWH(
          size.width - rect.right,
          rect.top,
          rect.width,
          rect.height,
        )
      : rect;

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final rowHeights = this.rowHeights;
    final children = <DashboardWidget, RenderBox>{};
    for (var child = firstChild; child != null; child = childAfter(child)) {
      children[_dataOf(child).card!] = child;
      if (rowHeights == null) {
        child.layout(
          BoxConstraints.tightFor(width: width),
          parentUsesSize: true,
        );
      }
    }
    final layout = dashboardFlowLayout(
      children.keys,
      width: width,
      gap: gap,
      twoColumns: twoColumns,
      heightOf: (card) => rowHeights == null
          ? children[card]!.size.height
          : dashboardFlowBoxHeight(card, rowHeights),
    );
    for (final MapEntry(key: card, value: child) in children.entries) {
      final target = layout.rects[card]!;
      final data = _dataOf(child);
      data.target = target;
      if (rowHeights != null) {
        child.layout(BoxConstraints.tight(target.size), parentUsesSize: true);
      }
    }
    size = constraints.constrain(Size(width, layout.height));
  }

  Offset _placeOf(RenderBox child) => visual(_dataOf(child).target).topLeft;

  @override
  void paint(PaintingContext context, Offset offset) {
    for (var child = firstChild; child != null; child = childAfter(child)) {
      context.paintChild(child, offset + _placeOf(child));
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (
      var child = lastChild;
      child != null;
      child = childBefore(child)
    ) {
      final card = child;
      final hit = result.addWithPaintOffset(
        offset: _placeOf(card),
        position: position,
        hitTest: (result, position) =>
            card.hitTest(result, position: position),
      );
      if (hit) {
        return true;
      }
    }
    return false;
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final place = _placeOf(child);
    transform.translateByDouble(place.dx, place.dy, 0, 1);
  }
}
