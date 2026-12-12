import 'package:flutter/widgets.dart';

/// Puts focus inside [child] as soon as the page is on screen, whichever way the viewer came in.
///
/// A control's `autofocus` only works when nothing in the route's focus scope holds focus; arriving from a card
/// menu, a rail, or a page that was just popped, Keith's screen node (or the closing menu's) can still hold it for
/// the first frames, so the page showed no focus ring for seconds. Until focus has landed inside once, this asks
/// for it each frame the page is the current route and nothing inside holds it: first [primary] (the control the
/// page wants, the tile Play starts on), else the first focusable control in reading order.
///
/// It stops for good at the first focus inside, so it never takes focus back from a sheet or the viewer's own
/// choice.
class NgFirstFocus extends StatefulWidget {
  const NgFirstFocus({super.key, required this.child, this.primary});

  final Widget child;

  /// The control the page wants focused first (null, or one not attached yet: the first in reading order).
  final FocusNode? Function()? primary;

  @override
  State<NgFirstFocus> createState() => _NgFirstFocusState();
}

class _NgFirstFocusState extends State<NgFirstFocus> {
  bool _landed = false;
  bool _scheduled = false;

  /// Frames given to a page that has nothing focusable yet (rows still loading) before it is left alone.
  int _tries = 0;
  static const int _maxTries = 40;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_check);
    _schedule();
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_check);
    super.dispose();
  }

  bool _inside(FocusNode? node) => node?.context?.findAncestorStateOfType<_NgFirstFocusState>() == this;

  /// Focus on a control the viewer can see: not a scope, and not one of the page's own plumbing nodes (a key
  /// catcher that skips traversal draws no ring, so focus sitting on it is no focus at all).
  bool _onControl(FocusNode? node) =>
      node != null && node is! FocusScopeNode && !node.skipTraversal && node.canRequestFocus && _inside(node);

  void _check() {
    if (_landed || !mounted) return;
    if (_onControl(FocusManager.instance.primaryFocus)) {
      _landed = true;
      FocusManager.instance.removeListener(_check);
      return;
    }
    _schedule();
  }

  void _schedule() {
    if (_scheduled || _landed || !mounted) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted || _landed) return;
      if (_onControl(FocusManager.instance.primaryFocus)) {
        _landed = true;
        return;
      }
      // Not while something else is on top (a sheet or a dialog): that one owns focus.
      if (ModalRoute.of(context)?.isCurrent == false) return;
      final node = _target();
      if (node != null) {
        node.requestFocus();
        return;
      }
      // Nothing to land on yet (the page is still loading its rows): look again next frame, for a while.
      if (++_tries < _maxTries) {
        WidgetsBinding.instance.scheduleFrame();
        _schedule();
      }
    });
  }

  FocusNode? _target() {
    final wanted = widget.primary?.call();
    if (wanted != null && wanted.context != null && wanted.canRequestFocus && _inside(wanted)) return wanted;
    final scope = FocusScope.of(context);
    final candidates = [
      for (final n in scope.traversalDescendants)
        if (n.canRequestFocus && !n.skipTraversal && n.context != null && n is! FocusScopeNode && _inside(n)) n,
    ];
    if (candidates.isEmpty) return null;
    candidates.sort((a, b) {
      final c = a.rect.top.compareTo(b.rect.top);
      return c != 0 ? c : a.rect.left.compareTo(b.rect.left);
    });
    return candidates.first;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
