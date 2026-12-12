import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../focus/dpad_navigator.dart';
import '../focus/ng_focus_key.dart';
import '../focus/ng_focus_scope.dart';
import '../focus/ng_focus_target.dart';
import 'ng_kit_theme.dart';

/// Builds a kit part for its current [NgPartState].
typedef NgPartBuilder = Widget Function(BuildContext context, NgPartState state);

/// The behaviour under every focusable kit part: focus (registered with the NG focus controller when [focusKey]
/// is given and a scope exists), OK on key up with the pressed frame shown while OK is down (at least
/// [NgKit.minPress]), "Hold OK" after 500 ms, taps, and the disabled rules of S3-KIT.md §1.
///
/// A disabled pill, tile, key, chip or icon button is skipped by the D-pad ([focusableWhenDisabled] false, the
/// default). A disabled list row stays focusable so its second line can say why ([focusableWhenDisabled] true).
/// OK only fires for a press whose key-down this part saw, so a key-up left over from the route below (a dialog
/// opened on key-down) never presses anything here.
class NgPressable extends StatefulWidget {
  const NgPressable({
    super.key,
    required this.builder,
    this.onPressed,
    this.onLongPress,
    this.focusKey,
    this.focusNode,
    this.autofocus = false,
    this.enabled = true,
    this.focusableWhenDisabled = false,
    this.chosen = false,
    this.destructive = false,
    this.onFocusChange,
    this.onKeyEvent,
    this.semanticLabel,
  });

  final NgPartBuilder builder;
  final VoidCallback? onPressed;

  /// "Hold OK" (500 ms) or the Menu key; null lets a long hold count as a normal press.
  final VoidCallback? onLongPress;
  final NgFocusKey? focusKey;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool enabled;
  final bool focusableWhenDisabled;
  final bool chosen;
  final bool destructive;
  final ValueChanged<bool>? onFocusChange;

  /// Gets every key event first; return [KeyEventResult.handled] to stop the default OK handling.
  final FocusOnKeyEventCallback? onKeyEvent;
  final String? semanticLabel;

  static const Duration holdDelay = Duration(milliseconds: 500);

  @override
  State<NgPressable> createState() => _NgPressableState();
}

class _NgPressableState extends State<NgPressable> {
  FocusNode? _ownNode;
  bool _focused = false;
  bool _pressed = false;
  bool _sawDown = false;
  bool _heldFired = false;
  DateTime? _pressStart;
  Timer? _holdTimer;
  Timer? _releaseTimer;

  FocusNode get _node => widget.focusNode ?? (_ownNode ??= FocusNode(debugLabel: widget.focusKey?.path));

  bool get _canFocus => widget.enabled || widget.focusableWhenDisabled;

  @override
  void initState() {
    super.initState();
    // A part built over a node that already holds focus (the page rebuilt its tiles around the same node, or asked
    // for focus before the part was mounted) gets no focus-change event: it must start out drawn focused, or the
    // ring is missing until the viewer's first key.
    _focused = _node.hasFocus;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _node.hasFocus != _focused) setState(() => _focused = _node.hasFocus);
    });
  }

  @override
  void didUpdateWidget(NgPressable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) _focused = _node.hasFocus;
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    _releaseTimer?.cancel();
    _ownNode?.dispose();
    super.dispose();
  }

  void _setPressed(bool value) {
    if (!mounted || _pressed == value) return;
    setState(() => _pressed = value);
  }

  void _press() {
    _releaseTimer?.cancel();
    _pressStart = DateTime.now();
    _setPressed(true);
    if (widget.onLongPress != null) {
      _holdTimer?.cancel();
      _holdTimer = Timer(NgPressable.holdDelay, () {
        _heldFired = true;
        _setPressed(false);
        widget.onLongPress?.call();
      });
    }
  }

  void _release({required bool fire}) {
    _holdTimer?.cancel();
    final held = _heldFired;
    _heldFired = false;
    final shown = _pressStart == null ? NgKit.minPress : DateTime.now().difference(_pressStart!);
    final rest = NgKit.minPress - shown;
    if (rest > Duration.zero) {
      _releaseTimer = Timer(rest, () => _setPressed(false));
    } else {
      _setPressed(false);
    }
    if (fire && !held && widget.enabled) widget.onPressed?.call();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final custom = widget.onKeyEvent?.call(node, event);
    if (custom == KeyEventResult.handled) return custom!;
    final key = event.logicalKey;
    if (key.isContextMenuKey && event is KeyDownEvent && widget.onLongPress != null && widget.enabled) {
      widget.onLongPress!();
      return KeyEventResult.handled;
    }
    if (!key.isSelectKey) return custom ?? KeyEventResult.ignored;
    if (!widget.enabled) return KeyEventResult.handled;
    if (event is KeyDownEvent) {
      _sawDown = true;
      _press();
      return KeyEventResult.handled;
    }
    if (event is KeyRepeatEvent) return KeyEventResult.handled;
    if (event is KeyUpEvent) {
      final fire = _sawDown;
      _sawDown = false;
      if (fire) _release(fire: true);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _onFocus(bool value) {
    if (!value) {
      _sawDown = false;
      _holdTimer?.cancel();
      _setPressed(false);
    }
    setState(() => _focused = value);
    widget.onFocusChange?.call(value);
  }

  @override
  Widget build(BuildContext context) {
    final state = NgPartState(
      focused: _focused,
      pressed: _pressed,
      disabled: !widget.enabled,
      chosen: widget.chosen,
      destructive: widget.destructive,
    );
    final child = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.enabled ? widget.onPressed : null,
      onLongPress: widget.enabled ? widget.onLongPress : null,
      child: Semantics(
        button: true,
        enabled: widget.enabled,
        selected: widget.chosen,
        label: widget.semanticLabel,
        child: widget.builder(context, state),
      ),
    );
    final key = widget.focusKey;
    if (key != null && NgFocusScope.maybeOf(context) != null) {
      return NgFocusTarget(
        focusKey: key,
        focusNode: _node,
        canRequestFocus: _canFocus,
        onKeyEvent: _onKey,
        onFocusChange: _onFocus,
        child: widget.autofocus ? _AutoFocus(node: _node, child: child) : child,
      );
    }
    return Focus(
      focusNode: _node,
      autofocus: widget.autofocus,
      canRequestFocus: _canFocus,
      skipTraversal: !_canFocus,
      onKeyEvent: _onKey,
      onFocusChange: _onFocus,
      child: child,
    );
  }
}

/// Requests focus for [node] once after the first frame (used under an NG focus target, which has no autofocus).
class _AutoFocus extends StatefulWidget {
  const _AutoFocus({required this.node, required this.child});

  final FocusNode node;
  final Widget child;

  @override
  State<_AutoFocus> createState() => _AutoFocusState();
}

class _AutoFocusState extends State<_AutoFocus> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.node.canRequestFocus) widget.node.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Swallows Up and Down inside a pill row so they do nothing there (S3-KIT §2.10: no wrap, Up/Down do nothing on a
/// dialog's pill row) and keeps Left/Right inside the row.
class NgPillRowKeys extends StatelessWidget {
  const NgPillRowKeys({super.key, required this.child, this.blockVertical = true});

  final Widget child;
  final bool blockVertical;

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
        final key = event.logicalKey;
        if (blockVertical && (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown)) {
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowRight) {
          final focused = FocusManager.instance.primaryFocus;
          if (focused == null) return KeyEventResult.ignored;
          final moved = focused.focusInDirection(
            key == LogicalKeyboardKey.arrowLeft ? TraversalDirection.left : TraversalDirection.right,
          );
          return moved ? KeyEventResult.handled : KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: child,
    );
  }
}
