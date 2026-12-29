import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../widgets/media_scroll_behavior.dart';
import '../theme/ng_tokens.dart';
import 'ng_kit_theme.dart';

/// A one-card look-ahead for a horizontal row (Nick 12-12: the focused card is never cut at the right edge).
/// Whenever focus lands on a card inside [child], the row scrolls (on the row scroll's own clock) until the card AND
/// the next card's width after it fit inside the viewport less [rightInset]; moving back left brings a card that
/// started left of [leftInset] back into view. A row that is already positioned that way does not move.
class NgLookAhead extends StatefulWidget {
  const NgLookAhead({super.key, required this.child, this.rightInset = 24, this.leftInset = 0, this.gap = 12});

  final Widget child;

  /// Room kept clear at the viewport's right edge after the look-ahead card.
  final double rightInset;

  /// A card whose left edge is left of this is scrolled back into view.
  final double leftInset;

  /// The space between cards, counted into the look-ahead.
  final double gap;

  @override
  State<NgLookAhead> createState() => _NgLookAheadState();
}

class _NgLookAheadState extends State<NgLookAhead> {
  final FocusNode _node = FocusNode(debugLabel: 'ng-look-ahead', canRequestFocus: false, skipTraversal: true);
  BuildContext? _last;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_focusChanged);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_focusChanged);
    _node.dispose();
    super.dispose();
  }

  void _focusChanged() {
    final primary = FocusManager.instance.primaryFocus;
    final ctx = primary?.context;
    if (!mounted || primary == null || ctx == null || !primary.ancestors.contains(_node)) {
      _last = null;
      return;
    }
    if (identical(ctx, _last)) return;
    _last = ctx;
    // After the frame: the row's own reveal (and a new card's layout) has settled by then.
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(ctx));
  }

  void _reveal(BuildContext card) {
    if (!mounted || !card.mounted) return;
    final scrollable = Scrollable.maybeOf(card, axis: Axis.horizontal);
    final cardBox = card.findRenderObject();
    final viewportBox = scrollable?.context.findRenderObject();
    if (scrollable == null || cardBox is! RenderBox || viewportBox is! RenderBox) return;
    if (!cardBox.attached || !viewportBox.attached || !cardBox.hasSize || !viewportBox.hasSize) return;
    // Only a row inside this widget: an outer horizontal scrollable is not ours to move.
    if (!_inside(viewportBox)) return;
    final position = scrollable.position;
    final rect = cardBox.localToGlobal(Offset.zero, ancestor: viewportBox) & cardBox.size;
    final limit = viewportBox.size.width - widget.rightInset;
    var delta = 0.0;
    final needRight = rect.right + rect.width + widget.gap;
    if (rect.left < widget.leftInset) {
      delta = rect.left - widget.leftInset;
    } else if (needRight > limit) {
      // Never push the card itself past the left edge for the sake of the card after it.
      delta = (needRight - limit).clamp(0.0, rect.left - widget.leftInset);
    }
    if (delta.abs() < .5) return;
    final target = (position.pixels + delta).clamp(position.minScrollExtent, position.maxScrollExtent);
    if ((target - position.pixels).abs() < .5) return;
    if (NgKit.debugFreezeMotion) {
      position.jumpTo(target);
    } else {
      unawaited(position.animateTo(target, duration: NgTokens.of(context).rowScroll, curve: Curves.easeOutCubic));
    }
  }

  bool _inside(RenderObject viewport) {
    final mine = context.findRenderObject();
    for (RenderObject? o = viewport; o != null; o = o.parent) {
      if (o == mine) return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _node,
    child: MediaRowInsets(left: widget.leftInset, child: widget.child),
  );
}
