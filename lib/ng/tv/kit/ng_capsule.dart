import 'package:flutter/widgets.dart';

import '../theme/ng_accent.dart';
import '../widgets/ng_ambient.dart';

/// The S4 detail-page capsule: a stadium of [height] whose [body] is drawn by the caller. Focused, it gets the
/// white ring with its canvas gap (outside the capsule) and an accent underglow; secondary glass capsules also
/// get the top specular rim. [fill] is the capsule's own fill (glass or the platinum gradient).
class NgCapsule extends StatelessWidget {
  const NgCapsule({
    super.key,
    required this.height,
    required this.focused,
    required this.child,
    this.width,
    this.color,
    this.gradient,
    this.border,
    this.rim = true,
    this.padding = EdgeInsets.zero,
    this.clip = false,
    this.glow = true,
    this.radius,
  });

  /// A corner radius for a squarer segment (default: a full stadium).
  final double? radius;

  final double height;
  final double? width;
  final bool focused;
  final Widget child;
  final Color? color;
  final Gradient? gradient;

  /// The hairline border colour at rest (null: none).
  final Color? border;
  final bool rim;
  final EdgeInsetsGeometry padding;

  /// Clip the child to the stadium (a progress hairline along the bottom).
  final bool clip;
  final bool glow;

  /// The top specular rim: white 26%.
  static const Color rimColor = Color(0x42FFFFFF);

  @override
  Widget build(BuildContext context) {
    final corner = radius ?? height / 2;
    final borderRadius = BorderRadius.circular(corner);
    final accent = NgAccent.color.value;
    Widget body = Container(
      width: width,
      height: height,
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        color: gradient == null ? color : null,
        gradient: gradient,
        border: border != null && !focused ? Border.all(color: border!) : null,
        boxShadow: focused && glow
            ? [
                const BoxShadow(color: Color(0xE6000000), blurRadius: 24, offset: Offset(0, 10), spreadRadius: -4),
                BoxShadow(color: accent.withValues(alpha: 0.5), blurRadius: 22, spreadRadius: -2),
              ]
            : null,
      ),
      foregroundDecoration: rim && !focused ? _RimDecoration(radius: corner) : null,
      child: child,
    );
    if (clip) body = ClipRRect(borderRadius: borderRadius, child: body);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (focused)
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: NgFocusRingPainter(radius: corner, gap: 4)),
            ),
          ),
        body,
      ],
    );
  }
}

/// A 1 dp stroke around the stadium that fades from [NgCapsule.rimColor] at the top to nothing by 45% of the height.
class _RimDecoration extends Decoration {
  const _RimDecoration({required this.radius});

  final double radius;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _RimPainter(radius);
}

class _RimPainter extends BoxPainter {
  _RimPainter(this.radius);

  final double radius;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size;
    if (size == null) return;
    final rect = (offset & size).deflate(0.5);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [NgCapsule.rimColor, Color(0x00FFFFFF)],
          stops: [0, 0.45],
        ).createShader(rect),
    );
  }
}
