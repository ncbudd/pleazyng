import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../focus/back_press.dart';
import '../../../focus/dpad_navigator.dart';
import '../kit/ng_kit_theme.dart';
import '../theme/ng_tokens.dart';

/// The scroll scrim of the detail pages (UI-RESEARCH round 2, ADOPT 2). The backdrop stays pinned; while focus is
/// on a row below the action row (cast, extras, more like this, the season's episodes) a smooth overlay in the
/// page colour fades in over it in 250 ms, from 40 % at the top to 90 % at the bottom, so those rows sit on a
/// clean dark canvas. Back from such a row moves focus up to the page's main action; Back from the action row
/// leaves the page as before.
///
/// A page makes one controller, wraps its action row(s) in [markAction], its whole content in [wrap], and puts a
/// [NgDetailScrimLayer] between the backdrop and the content.
class NgDetailScrimController extends ChangeNotifier {
  /// [primary] is the node Back returns to (the Play tile): it is asked for when Back is pressed.
  NgDetailScrimController({required this.primary, this.onStepUp}) {
    FocusManager.instance.addListener(_check);
  }

  final FocusNode? Function() primary;

  /// Takes the step up itself when the primary node may not be built (a lazy list that scrolled past it): Back must
  /// never be swallowed by a step that cannot happen.
  final VoidCallback? onStepUp;

  final FocusNode _page = FocusNode(debugLabel: 'ng-detail-scrim', skipTraversal: true, canRequestFocus: false);
  final Map<String, FocusNode> _actions = {};
  final BackPressGate _gate = BackPressGate();
  bool _lower = false;

  /// Whether focus is on a row below the action row.
  bool get lower => _lower;

  /// Opacity of the scrim at its top and bottom edge while [lower].
  // R2: scrolled past the action row the art is nearly gone (at most ~12% shows through with the page tone).
  static const double topStrength = .8;
  static const double bottomStrength = .96;
  static const Duration ramp = Duration(milliseconds: 250);

  static bool _within(FocusNode node, FocusNode ancestor) =>
      identical(node, ancestor) || node.ancestors.contains(ancestor);

  void _check() {
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null || !_within(focus, _page)) return;
    final inAction = _actions.values.any((a) => _within(focus, a));
    if (inAction == !_lower) return;
    _lower = !inAction;
    notifyListeners();
  }

  /// [child] is part of the action row: focus inside it is "up", not "below".
  Widget markAction(String id, Widget child) => Focus(
    focusNode: _actions.putIfAbsent(
      id,
      () => FocusNode(debugLabel: 'ng-scrim-action $id', skipTraversal: true, canRequestFocus: false),
    ),
    skipTraversal: true,
    canRequestFocus: false,
    child: child,
  );

  /// The page's content: tracks where focus is and applies the Back step up.
  Widget wrap(Widget child) => Actions(
    actions: {SystemBackIntent: _SystemBackUp(this)},
    child: Focus(
      focusNode: _page,
      skipTraversal: true,
      canRequestFocus: false,
      onKeyEvent: (node, event) {
        if (!event.logicalKey.isBackKey) return KeyEventResult.ignored;
        // Only a press that starts below the action row is ours; the page's own Back (leave) is untouched.
        if (event is KeyDownEvent && !_canStepUp) return KeyEventResult.ignored;
        if (event is! KeyDownEvent && !_gate.isArmed) return KeyEventResult.ignored;
        return _gate.handle(event, stepUp);
      },
      child: child,
    ),
  );

  bool get _canStepUp => _lower && (onStepUp != null || primary()?.context != null);

  /// Moves focus to the page's main action.
  void stepUp() {
    final custom = onStepUp;
    if (custom != null) {
      custom();
    } else {
      primary()?.requestFocus();
    }
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_check);
    _page.dispose();
    for (final n in _actions.values) {
      n.dispose();
    }
    super.dispose();
  }
}

/// System Back (gesture, or the key after a native IME) takes the same step up.
class _SystemBackUp extends Action<SystemBackIntent> {
  _SystemBackUp(this.controller);

  final NgDetailScrimController controller;

  @override
  bool isEnabled(SystemBackIntent intent) => controller._canStepUp;

  @override
  Object? invoke(SystemBackIntent intent) {
    controller.stepUp();
    return true;
  }
}

/// The overlay itself: nothing at rest; while [NgDetailScrimController.lower] a vertical ramp of the page colour.
class NgDetailScrimLayer extends StatelessWidget {
  const NgDetailScrimLayer({super.key, required this.controller, this.strength = 1});

  final NgDetailScrimController controller;

  /// Scales both ends (a page whose art is already dark uses less).
  final double strength;

  @override
  Widget build(BuildContext context) {
    final base = NgTokens.of(context).base;
    const top = NgDetailScrimController.topStrength;
    const bottom = NgDetailScrimController.bottomStrength;
    // Eased in five stops so the ramp shows no band.
    final alphas = [
      for (final f in const [0.0, .25, .5, .75, 1.0]) (top + (bottom - top) * f * f * (3 - 2 * f)) * strength,
    ];
    return IgnorePointer(
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => AnimatedOpacity(
          opacity: controller.lower ? 1 : 0,
          duration: NgKit.debugFreezeMotion ? Duration.zero : NgDetailScrimController.ramp,
          curve: NgKit.ease,
          child: SizedBox.expand(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [for (final a in alphas) base.withValues(alpha: a)],
                  stops: const [0, .25, .5, .75, 1],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// R3: while the page is scrolled (focus on a row below the action row) the top edge fades into the page colour over
/// 48 dp, drawn above the content, so the sliver of the row that scrolled off never hard-clips at y 0. Eased in
/// five stops so the fade shows no band.
class NgDetailTopFade extends StatelessWidget {
  const NgDetailTopFade({super.key, required this.controller});

  final NgDetailScrimController controller;

  static const double height = 64;

  @override
  Widget build(BuildContext context) {
    final base = NgTokens.of(context).base;
    final alphas = [
      for (final f in const [0.0, .25, .5, .75, 1.0]) 1 - f * f * (3 - 2 * f),
    ];
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      height: height,
      child: IgnorePointer(
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) => AnimatedOpacity(
            opacity: controller.lower ? 1 : 0,
            duration: NgKit.debugFreezeMotion ? Duration.zero : NgDetailScrimController.ramp,
            curve: NgKit.ease,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [for (final a in alphas) base.withValues(alpha: a)],
                  stops: const [0, .25, .5, .75, 1],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
