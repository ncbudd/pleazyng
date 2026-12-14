import 'package:flutter/widgets.dart';

import '../../core/memory/ng_memory_store.dart';
import 'ng_focus_controller.dart';

/// Provides an [NgFocusController] to its subtree, creating and owning one if omitted.
class NgFocusScope extends StatefulWidget {
  /// Creates a focus scope backed by [memory] or an externally managed [controller].
  const NgFocusScope({super.key, required this.memory, this.controller, required this.child});

  /// Route-scoped memory passed to an internally created [NgFocusController].
  final NgRouteMemory memory;

  /// Optional external controller; when null, this widget creates and disposes its own.
  final NgFocusController? controller;

  /// Subtree that receives access to the scope's [NgFocusController].
  final Widget child;

  /// Returns the nearest ancestor [NgFocusController], registering an inherited dependency.
  static NgFocusController of(BuildContext context) {
    final inherited = context.dependOnInheritedWidgetOfExactType<_NgFocusScopeInherited>();
    assert(inherited != null, 'No NgFocusScope found in context');
    return inherited!.controller;
  }

  /// Returns the nearest ancestor [NgFocusController], or `null`, registering an inherited dependency so a
  /// target or region re-registers when the scope's controller changes.
  static NgFocusController? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<_NgFocusScopeInherited>()?.controller;
  }

  @override
  State<NgFocusScope> createState() => _NgFocusScopeState();
}

class _NgFocusScopeState extends State<NgFocusScope> {
  late NgFocusController _controller;
  late bool _ownsController;

  @override
  void initState() {
    super.initState();
    _initController();
  }

  void _initController() {
    final external = widget.controller;
    if (external != null) {
      _controller = external;
      _ownsController = false;
    } else {
      _controller = NgFocusController(memory: widget.memory);
      _ownsController = true;
    }
  }

  @override
  void didUpdateWidget(NgFocusScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.controller, oldWidget.controller)) {
      if (_ownsController) {
        _controller.dispose();
      }
      _initController();
    } else if (_ownsController && !identical(widget.memory, oldWidget.memory)) {
      _controller.dispose();
      _controller = NgFocusController(memory: widget.memory);
    }
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _NgFocusScopeInherited(controller: _controller, child: widget.child);
  }
}

class _NgFocusScopeInherited extends InheritedWidget {
  const _NgFocusScopeInherited({required this.controller, required super.child});

  final NgFocusController controller;

  @override
  bool updateShouldNotify(_NgFocusScopeInherited oldWidget) => !identical(oldWidget.controller, controller);
}
