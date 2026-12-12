import 'package:flutter/widgets.dart';

/// Puts focus on the first control inside [child] when it opens and whenever focus is anywhere outside it while
/// this surface is the top route. A row's own autofocus loses to Keith's screen node on the device (the player
/// holds it while a sheet opens), so a sheet that must be a real focus scope asks for focus itself.
class NgTakeFocus extends StatefulWidget {
  const NgTakeFocus({super.key, required this.child});

  final Widget child;

  @override
  State<NgTakeFocus> createState() => _NgTakeFocusState();
}

class _NgTakeFocusState extends State<NgTakeFocus> {
  final FocusNode _node = FocusNode(debugLabel: 'ng-take-focus', canRequestFocus: false, skipTraversal: true);
  bool _pending = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_check);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_check);
    _node.dispose();
    super.dispose();
  }

  bool get _inside {
    final primary = FocusManager.instance.primaryFocus;
    return primary != null && primary != _node && primary.ancestors.contains(_node);
  }

  void _check() {
    if (!mounted || _pending || _inside) return;
    // A dialog opened over this surface owns focus for now.
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    _pending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pending = false;
      if (!mounted || _inside) return;
      if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
      for (final n in _node.traversalDescendants) {
        if (n.canRequestFocus && !n.skipTraversal && n.context != null) {
          n.requestFocus();
          return;
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) => Focus(focusNode: _node, child: widget.child);
}
