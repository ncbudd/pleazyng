import 'package:flutter/widgets.dart';

import 'ng_focus_controller.dart';
import 'ng_focus_key.dart';
import 'ng_focus_scope.dart';

/// Wraps a subtree in a [FocusTraversalGroup] and registers a focus region with [NgFocusScope].
class NgFocusRegion extends StatefulWidget implements NgFocusRegionHandle {
  /// Creates a focus region registered under [regionKey].
  const NgFocusRegion({super.key, required this.regionKey, this.initial, this.remembered = true, required this.child});

  @override
  final NgFocusKey regionKey;

  @override
  final NgFocusKey? initial;

  @override
  final bool remembered;

  /// Child subtree grouped within this region's [FocusTraversalGroup].
  final Widget child;

  @override
  State<NgFocusRegion> createState() => _NgFocusRegionState();
}

class _NgFocusRegionState extends State<NgFocusRegion> {
  NgFocusController? _controller;
  NgFocusRegionHandle? _registeredRegion;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncRegistration();
  }

  @override
  void didUpdateWidget(NgFocusRegion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.regionKey != oldWidget.regionKey ||
        widget.initial != oldWidget.initial ||
        widget.remembered != oldWidget.remembered) {
      _syncRegistration(forceUpdate: true);
    }
  }

  void _syncRegistration({bool forceUpdate = false}) {
    final nextController = NgFocusScope.maybeOf(context);
    if (!forceUpdate && identical(_controller, nextController) && _registeredRegion != null) {
      return;
    }

    _unregisterCurrent();
    _controller = nextController;
    if (nextController != null) {
      nextController.registerRegion(widget);
      _registeredRegion = widget;
    }
  }

  void _unregisterCurrent() {
    final controller = _controller;
    final region = _registeredRegion;
    if (controller != null && region != null) {
      controller.unregisterRegion(region);
    }
    _registeredRegion = null;
  }

  @override
  void dispose() {
    _unregisterCurrent();
    _controller = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FocusTraversalGroup(child: widget.child);
  }
}
