import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';

import 'ng_look_ahead.dart';

/// Left and Right inside a horizontal strip stay in that strip: at its first or last control the key holds (does
/// nothing) instead of letting the default traversal pick a control of another row (Nick 12-12: "scrolling to the
/// very edge takes you down a row"). Where a neighbour exists on the same row the key is left to the default
/// traversal, which also scrolls it into view.
///
/// [leftExit] lets Left at the first control through (a strip that sits beside the rail).
class NgRowHold extends StatelessWidget {
  const NgRowHold({super.key, required this.child, this.leftExit = false});

  final Widget child;
  final bool leftExit;

  /// The control of [candidates] right (or left) of [from] on its own row, or null at the row's end.
  static FocusNode? neighbour(FocusNode from, Iterable<FocusNode> candidates, {required bool right}) {
    if (!from.hasPrimaryFocus && from.context == null) return null;
    final at = from.rect;
    FocusNode? best;
    var bestGap = double.infinity;
    for (final c in candidates) {
      if (identical(c, from) || !c.canRequestFocus || c.context == null) continue;
      final r = c.rect;
      // Same row: the vertical centres are within half a control of each other.
      if ((r.center.dy - at.center.dy).abs() > at.height / 2) continue;
      final gap = right ? r.center.dx - at.center.dx : at.center.dx - r.center.dx;
      if (gap <= 0 || gap >= bestGap) continue;
      best = c;
      bestGap = gap;
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    // Every row that holds at its ends also scrolls with a one-card look-ahead (the focused card is never cut).
    return NgLookAhead(
      child: Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (node, event) {
        if (event is KeyUpEvent) return KeyEventResult.ignored;
        final key = event.logicalKey;
        final right = key == LogicalKeyboardKey.arrowRight;
        if (!right && key != LogicalKeyboardKey.arrowLeft) return KeyEventResult.ignored;
        final from = FocusManager.instance.primaryFocus;
        if (from == null || from == node) return KeyEventResult.ignored;
        if (neighbour(from, node.traversalDescendants, right: right) != null) return KeyEventResult.ignored;
        if (!right && leftExit) return KeyEventResult.ignored;
        return KeyEventResult.handled;
      },
      child: child,
    ));
  }
}
