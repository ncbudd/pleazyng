import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme/ng_tokens.dart';

/// Draws the TV focus ring around whatever inside [child] holds the remote.
///
/// For sections a TV page shows as the shared screens build them (Material buttons, ink cards): their own focus
/// mark is a faint tint made for a keyboard next to a pointer, which cannot be seen from a sofa. The kit's own
/// controls draw their own focus and do not go in here.
class NgForeignFocusRing extends StatefulWidget {
  const NgForeignFocusRing({super.key, required this.child, this.radius = 12});

  final Widget child;

  /// The corner of the ring around a card. A control as low as a button gets a fully rounded ring instead.
  final double radius;

  @override
  State<NgForeignFocusRing> createState() => _NgForeignFocusRingState();
}

class _NgForeignFocusRingState extends State<NgForeignFocusRing> {
  final FocusNode _scope = FocusNode(debugLabel: 'foreign focus ring', canRequestFocus: false, skipTraversal: true);
  final ValueNotifier<Rect?> _rect = ValueNotifier(null);
  bool _measureScheduled = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_measure);
  }

  @override
  void didUpdateWidget(NgForeignFocusRing old) {
    super.didUpdateWidget(old);
    // What is above the focused control can load late and push it down.
    _scheduleMeasure();
  }

  void _scheduleMeasure() {
    if (_measureScheduled) return;
    _measureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureScheduled = false;
      _measure();
    });
  }

  /// The focused control's place in this widget's own box, so the ring scrolls with the page.
  void _measure() {
    if (!mounted) return;
    final focused = FocusManager.instance.primaryFocus;
    final box = context.findRenderObject();
    if (focused == null || !focused.ancestors.contains(_scope) || box is! RenderBox || !box.hasSize) {
      _rect.value = null;
      return;
    }
    final global = focused.rect;
    _rect.value = Rect.fromPoints(box.globalToLocal(global.topLeft), box.globalToLocal(global.bottomRight));
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_measure);
    _scope.dispose();
    _rect.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final focus = NgTokens.of(context).focus;
    return CustomPaint(
      foregroundPainter: _RingPainter(
        rect: _rect,
        radius: widget.radius,
        width: focus.cardRingWidth > 0 ? focus.cardRingWidth : 2,
        color: focus.ring,
      ),
      child: Focus(
        focusNode: _scope,
        child: NotificationListener<ScrollNotification>(
          onNotification: (_) {
            // A shelf can move the focused control without changing focus.
            _scheduleMeasure();
            return false;
          },
          child: widget.child,
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.rect, required this.radius, required this.width, required this.color})
    : super(repaint: rect);

  final ValueListenable<Rect?> rect;
  final double radius;
  final double width;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final at = rect.value;
    if (at == null) return;
    // Just outside the control, so the ring does not cover its edge.
    final corner = at.height <= 48 ? at.height / 2 : radius;
    final ring = RRect.fromRectAndRadius(at.inflate(width / 2 + 1), Radius.circular(corner + width / 2 + 1));
    canvas.drawRRect(
      ring,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.radius != radius || old.width != width || old.color != color || old.rect != rect;
}
