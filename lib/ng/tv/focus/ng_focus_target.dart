import 'package:flutter/widgets.dart';

import 'ng_focus_controller.dart';
import 'ng_focus_key.dart';
import 'ng_focus_scope.dart';

/// Behaviour-only wrapper that registers a [FocusNode] under [focusKey] in [NgFocusScope].
class NgFocusTarget extends StatefulWidget {
  /// Creates a focus target registered under [focusKey].
  const NgFocusTarget({
    super.key,
    required this.focusKey,
    required this.child,
    this.focusNode,
    this.canRequestFocus = true,
    this.onKeyEvent,
    this.onFocusChange,
    this.debugLabel,
  });

  /// Stable key under which this target is registered in [NgFocusController].
  final NgFocusKey focusKey;

  /// Child widget wrapped by the underlying [Focus].
  final Widget child;

  /// Optional external [FocusNode]; when omitted, this widget creates and disposes its own.
  final FocusNode? focusNode;

  /// Whether this target's [Focus] widget can receive focus.
  final bool canRequestFocus;

  /// Key event callback forwarded to the underlying [Focus] widget.
  final FocusOnKeyEventCallback? onKeyEvent;

  /// Focus change callback forwarded to the underlying [Focus] widget.
  final ValueChanged<bool>? onFocusChange;

  /// Debug label used for an owned [FocusNode]; defaults to `focusKey.path`.
  final String? debugLabel;

  @override
  State<NgFocusTarget> createState() => _NgFocusTargetState();
}

class _NgFocusTargetState extends State<NgFocusTarget> {
  FocusNode? _ownedNode;
  NgFocusController? _controller;
  NgFocusKey? _registeredKey;
  FocusNode? _registeredNode;

  FocusNode get _effectiveNode => widget.focusNode ?? _ownedNode!;

  @override
  void initState() {
    super.initState();
    if (widget.focusNode == null) {
      _ownedNode = FocusNode(debugLabel: widget.debugLabel ?? widget.focusKey.path);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncRegistration();
  }

  @override
  void didUpdateWidget(NgFocusTarget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.focusNode, oldWidget.focusNode)) {
      _unregisterCurrent();
      if (widget.focusNode == null) {
        _ownedNode = FocusNode(debugLabel: widget.debugLabel ?? widget.focusKey.path);
      } else {
        _ownedNode?.dispose();
        _ownedNode = null;
      }
    } else if (_ownedNode != null &&
        (widget.debugLabel != oldWidget.debugLabel || widget.focusKey != oldWidget.focusKey)) {
      _ownedNode!.debugLabel = widget.debugLabel ?? widget.focusKey.path;
    }
    _syncRegistration();
  }

  void _syncRegistration() {
    final nextController = NgFocusScope.maybeOf(context);
    final nextKey = widget.focusKey;
    final nextNode = _effectiveNode;

    if (identical(_controller, nextController) && _registeredKey == nextKey && identical(_registeredNode, nextNode)) {
      return;
    }

    _unregisterCurrent();
    _controller = nextController;
    if (nextController != null) {
      nextController.register(nextKey, nextNode);
      _registeredKey = nextKey;
      _registeredNode = nextNode;
    }
  }

  void _unregisterCurrent() {
    final controller = _controller;
    final key = _registeredKey;
    final node = _registeredNode;
    if (controller != null && key != null && node != null) {
      controller.unregister(key, node);
    }
    _registeredKey = null;
    _registeredNode = null;
  }

  @override
  void dispose() {
    _unregisterCurrent();
    _controller = null;
    _ownedNode?.dispose();
    _ownedNode = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _effectiveNode,
      canRequestFocus: widget.canRequestFocus,
      onKeyEvent: widget.onKeyEvent,
      onFocusChange: widget.onFocusChange,
      child: widget.child,
    );
  }
}
