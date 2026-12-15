import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../core/prefs/ng_prefs.dart';
import '../theme/ng_obsidian.dart';
import '../theme/ng_perf.dart';

/// The live backdrop of the liquid glass: blur 20 and saturate 140%. Used ONLY by the rail, the tab bar and modals
/// (S4: never one per card). With "Reduce transparency" on it paints nothing and the surface is opaque.
class NgGlassBackdrop extends StatelessWidget {
  const NgGlassBackdrop({
    super.key,
    required this.child,
    this.borderRadius = BorderRadius.zero,
    this.blur,
    this.live = true,
  });

  /// False paints no backdrop filter (the rail at rest: its fill is nearly opaque, the blur is not visible).
  final bool live;

  /// "Reduce transparency" or the reduced-performance tier: no live backdrop, opaque panels.
  static bool get flat => NgPrefs.reduceTransparency || NgPerf.reduced;

  /// Overrides the blur sigma (modals: 24).
  final double? blur;

  final Widget child;
  final BorderRadius borderRadius;

  static final Map<double, ui.ImageFilter> _filters = {};

  /// blur, then a saturation boost ([ColorFilter.matrix], luminance weights 0.2126 / 0.7152 / 0.0722).
  static ui.ImageFilter get filter => _filter(NgObsidian.glassBlur);

  static ui.ImageFilter _filter(double blur) => _filters.putIfAbsent(blur, () {
    const s = NgObsidian.glassSaturation;
    const lr = 0.2126, lg = 0.7152, lb = 0.0722;
    const ir = (1 - s) * lr, ig = (1 - s) * lg, ib = (1 - s) * lb;
    return ui.ImageFilter.compose(
      outer: const ColorFilter.matrix(<double>[
        ir + s, ig, ib, 0, 0, //
        ir, ig + s, ib, 0, 0,
        ir, ig, ib + s, 0, 0,
        0, 0, 0, 1, 0,
      ]),
      inner: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur, tileMode: TileMode.clamp),
    );
  });

  @override
  Widget build(BuildContext context) {
    if (flat || !live) return ClipRRect(borderRadius: borderRadius, child: child);
    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(filter: blur == null ? filter : _filter(blur!), child: child),
    );
  }
}

// ignore: unused-code
/// A liquid-glass surface: white 6 to 10% fill (135 degrees), the live backdrop, a 1 dp border with a brighter top
/// rim, and an inner top highlight. [modal] uses the stronger highlight (.14).
class NgGlass extends StatelessWidget {
  const NgGlass({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(20)),
    this.modal = false,
    this.chip = false,
    this.blur = true,
    this.underlay,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final bool modal;

  /// The header chip look (tab bar, round more button): obsidian fill 56%, border 22% with a 32% top rim.
  final bool chip;

  /// Off for surfaces that sit over flat page colour (no gain from a blur).
  final bool blur;

  /// Painted under the fill (an obsidian base so text over art stays legible when the blur is off).
  final Color? underlay;

  @override
  Widget build(BuildContext context) {
    final reduce = NgGlassBackdrop.flat;
    final fill = DecoratedBox(
      decoration: BoxDecoration(
        color: reduce ? const Color(0xFF14171C) : (chip ? const Color(0x8F0A0C10) : underlay),
        gradient: chip
            ? null
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  NgObsidian.platinum.withValues(alpha: NgObsidian.glassFillHigh),
                  NgObsidian.platinum.withValues(alpha: NgObsidian.glassFillLow),
                ],
              ),
      ),
      child: child,
    );
    return CustomPaint(
      foregroundPainter: NgGlassEdgePainter(
        radius: borderRadius,
        highlight: modal ? NgObsidian.glassInnerHighlightModal : NgObsidian.glassInnerHighlight,
        border: chip ? 0.22 : NgObsidian.glassBorder,
        topRim: chip ? 0.32 : NgObsidian.glassTopRim,
      ),
      child: blur
          ? NgGlassBackdrop(borderRadius: borderRadius, child: fill)
          : ClipRRect(borderRadius: borderRadius, child: fill),
    );
  }
}

/// The glass edge: a 1 dp border at 12% white whose top rim is 22% (fading down the first 30%), and the inner top
/// highlight (a 1 dp lit crescent just inside the top edge).
class NgGlassEdgePainter extends CustomPainter {
  const NgGlassEdgePainter({
    required this.radius,
    this.highlight = NgObsidian.glassInnerHighlight,
    this.border = NgObsidian.glassBorder,
    this.topRim = NgObsidian.glassTopRim,
  });

  final BorderRadius radius;
  final double highlight;
  final double border;
  final double topRim;

  @override
  void paint(Canvas canvas, Size size) {
    final outer = radius.toRRect(Offset.zero & size);
    final inner = outer.deflate(1);
    final ring = Path()
      ..fillType = PathFillType.evenOdd
      ..addRRect(outer)
      ..addRRect(inner);
    canvas.drawPath(
      ring,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, size.height),
          [
            NgObsidian.platinum.withValues(alpha: topRim),
            NgObsidian.platinum.withValues(alpha: border),
            NgObsidian.platinum.withValues(alpha: border),
          ],
          const [0, 0.3, 1],
        ),
    );
    canvas.save();
    canvas.clipRRect(inner);
    final lit = Path()
      ..fillType = PathFillType.evenOdd
      ..addRRect(inner)
      ..addRRect(inner.shift(const Offset(0, 1)));
    canvas.drawPath(lit, Paint()..color = NgObsidian.platinum.withValues(alpha: highlight));
    canvas.restore();
  }

  @override
  bool shouldRepaint(NgGlassEdgePainter old) =>
      old.radius != radius || old.highlight != highlight || old.border != border || old.topRim != topRim;
}
