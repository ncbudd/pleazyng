import 'package:flutter/widgets.dart';

import '../theme/ng_tokens.dart';

/// The S5 button surface: a rounded rectangle of [height] whose [child] is drawn by the caller. At rest it is a
/// quiet surface (white 8.5% over whatever is behind, a 1 px white-7% border, 10 px radius = 6.25 dp). Focus alone
/// turns it white (#F5F7FA, text #07080B): the caller draws its text in [NgCapsule.ink] when [focused]. No ring,
/// no platinum resting fill.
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

  /// A corner radius other than the standard 6.25 dp.
  final double? radius;

  final double height;
  final double? width;
  final bool focused;
  final Widget child;

  /// The rest fill (default [restFill]).
  final Color? color;
  final Gradient? gradient;

  /// The hairline border colour at rest (default [restBorder]).
  final Color? border;

  /// Kept for call sites; S5 has no specular rim.
  final bool rim;
  final EdgeInsetsGeometry padding;

  /// Clip the child to the surface (a progress hairline along the bottom).
  final bool clip;
  final bool glow;

  /// Kept for older call sites.
  static const Color rimColor = Color(0x42FFFFFF);

  /// S5 tokens: white 8.5% at rest, a 1 px white-7% border, white (#F5F7FA) with ink #07080B when focused.
  static const Color restFill = Color(0x15FFFFFF);
  static const Color restBorder = Color(0x12FFFFFF);
  static const Color focusFill = Color(0xFFF5F7FA);
  static const Color ink = Color(0xFF07080B);
  static const double restRadius = 6.25;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final borderRadius = BorderRadius.circular(radius ?? restRadius);
    Widget body = Container(
      width: width,
      height: height,
      padding: padding,
      // The white focus fill needs an outline on a light canvas.
      foregroundDecoration: focused && tokens.light
          ? BoxDecoration(
              borderRadius: borderRadius,
              border: Border.all(color: tokens.focus.ring, width: 2),
            )
          : null,
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        color: focused ? focusFill : (gradient == null ? (color ?? (tokens.light ? tokens.restFill : restFill)) : null),
        gradient: focused ? null : gradient,
        border: focused ? null : Border.all(color: border ?? (tokens.light ? tokens.innerLine : restBorder)),
        boxShadow: focused && glow
            ? const [BoxShadow(color: Color(0x94000000), blurRadius: 18, offset: Offset(0, 8), spreadRadius: -2)]
            : null,
      ),
      child: child,
    );
    if (clip) body = ClipRRect(borderRadius: borderRadius, child: body);
    return body;
  }
}
