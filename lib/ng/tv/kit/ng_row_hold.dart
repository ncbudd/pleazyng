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
  const NgRowHold({super.key, required this.child, this.leftExit = false, this.clipLeft});

  final Widget child;
  final bool leftExit;

  /// A strip that scrolls under the page margin: the strip's left edge in its own box (the page margin less a hair).
  /// What has scrolled past is cut there, so no card is ever cut at the screen's edge. Null: no clip.
  final double? clipLeft;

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
    // With a clip, a focused card is brought to the page margin (clipLeft + 3) at the latest, so the clip - 5 dp
    // left of it, room for the ring and the lift - can only ever cut cards that lie before the focused one.
    return NgLookAhead(
      leftInset: clipLeft == null ? 0 : clipLeft! + 3,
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
        child: clipLeft == null ? child : ClipRect(clipper: NgLeadClip(clipLeft! - 5), child: child),
      ),
    );
  }
}

/// Cuts a strip at [left] and leaves room all round the rest for a focused card's glow and scale.
class NgLeadClip extends CustomClipper<Rect> {
  const NgLeadClip(this.left);

  final double left;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(left, -400, size.width + 400, size.height + 400);

  @override
  bool shouldReclip(NgLeadClip oldClipper) => oldClipper.left != left;
}
