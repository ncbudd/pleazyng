import 'package:flutter/widgets.dart';

import '../../../focus/back_press.dart';
import '../../../focus/dpad_navigator.dart';

/// Priority rungs evaluated in order when handling Back before the navigator.
enum NgBackRung { closeOverlay, leaveMode, returnToFirstRegion, popRoute, focusRail, goHome }

/// A conditional step registered on an [NgBackLadder].
class NgBackStep {
  /// Creates a Back step on [rung] that runs when [isActive] returns `true`.
  const NgBackStep({required this.rung, required this.isActive, required this.run, this.debugLabel});

  /// Priority rung this step belongs to.
  final NgBackRung rung;

  /// Whether this step is currently eligible to handle Back.
  final bool Function() isActive;

  /// Action executed when this step wins Back handling.
  final VoidCallback run;

  /// Optional label for diagnostics.
  final String? debugLabel;
}

/// Result of consulting [NgBackLadder.handleBack].
enum NgBackOutcome { handled, exitArmed, exit }

class _LadderEntry {
  _LadderEntry(this.step);

  final NgBackStep step;
}

/// Ordered Back policy consulted before route exit, with a two-press exit confirmation window.
class NgBackLadder {
  /// Creates a Back ladder calling [onExit] when confirmed and [onExitArmed] when armed.
  NgBackLadder({
    required this.onExit,
    this.onExitArmed,
    DateTime Function()? clock,
    this.exitWindow = const Duration(seconds: 3),
  }) : _clock = clock ?? DateTime.now;

  /// Called when a second Back inside [exitWindow] confirms exit.
  final VoidCallback onExit;

  /// Called when a Back that no step handled arms the exit window.
  final VoidCallback? onExitArmed;
  final DateTime Function() _clock;

  /// Window within which a second Back press confirms exit when no step is active.
  final Duration exitWindow;

  final List<_LadderEntry> _steps = <_LadderEntry>[];
  DateTime? _armedAt;
  NgBackRung? _lastRung;

  /// Adds [step] to the ladder and returns a callback that removes that registration.
  VoidCallback add(NgBackStep step) {
    final entry = _LadderEntry(step);
    _steps.add(entry);
    return () => _steps.removeWhere((candidate) => identical(candidate, entry));
  }

  /// Evaluates rungs in enum order (most recently added active step wins) or handles exit arming.
  NgBackOutcome handleBack() {
    for (final rung in NgBackRung.values) {
      for (var i = _steps.length - 1; i >= 0; i--) {
        final step = _steps[i].step;
        if (step.rung == rung && step.isActive()) {
          _armedAt = null;
          _lastRung = rung;
          step.run();
          return NgBackOutcome.handled;
        }
      }
    }

    _lastRung = null;
    final now = _clock();
    final armedAt = _armedAt;
    if (armedAt != null && now.difference(armedAt) < exitWindow) {
      _armedAt = null;
      onExit();
      return NgBackOutcome.exit;
    }

    _armedAt = now;
    onExitArmed?.call();
    return NgBackOutcome.exitArmed;
  }

  /// Whether exit confirmation is currently armed.
  bool get exitArmed => _armedAt != null;

  /// Rung of the last handled step, or `null` after exit outcomes.
  NgBackRung? get lastRung => _lastRung;
}

/// Exposes an [NgBackLadder] and intercepts Back key presses for its subtree via [BackPressGate].
class NgBackLadderScope extends StatefulWidget {
  /// Creates a scope wiring [ladder] to Back key events from [child].
  const NgBackLadderScope({super.key, required this.ladder, required this.child});

  /// The Back ladder consulted on Back key presses.
  final NgBackLadder ladder;

  /// Subtree wrapped by this Back key handler.
  final Widget child;

  /// Returns the nearest ancestor [NgBackLadder], registering an inherited dependency.
  static NgBackLadder of(BuildContext context) {
    final inherited = context.dependOnInheritedWidgetOfExactType<_NgBackLadderInherited>();
    assert(inherited != null, 'No NgBackLadderScope found in context');
    return inherited!.ladder;
  }

  /// Returns the nearest ancestor [NgBackLadder] without registering a dependency, or `null`.
  static NgBackLadder? maybeOf(BuildContext context) {
    return context.getInheritedWidgetOfExactType<_NgBackLadderInherited>()?.ladder;
  }

  @override
  State<NgBackLadderScope> createState() => _NgBackLadderScopeState();
}

class _NgBackLadderScopeState extends State<NgBackLadderScope> {
  final BackPressGate _gate = BackPressGate();

  @override
  void didUpdateWidget(NgBackLadderScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.ladder, oldWidget.ladder)) {
      _gate.reset();
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (!event.logicalKey.isBackKey) {
      return KeyEventResult.ignored;
    }
    return _gate.handle(event, () => widget.ladder.handleBack());
  }

  @override
  Widget build(BuildContext context) {
    return _NgBackLadderInherited(
      ladder: widget.ladder,
      child: Focus(canRequestFocus: false, skipTraversal: true, onKeyEvent: _handleKeyEvent, child: widget.child),
    );
  }
}

class _NgBackLadderInherited extends InheritedWidget {
  const _NgBackLadderInherited({required this.ladder, required super.child});

  final NgBackLadder ladder;

  @override
  bool updateShouldNotify(_NgBackLadderInherited oldWidget) => !identical(oldWidget.ladder, ladder);
}
