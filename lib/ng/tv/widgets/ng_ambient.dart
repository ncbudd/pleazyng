import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';

import '../theme/ng_accent.dart';
import '../theme/ng_obsidian.dart';
import '../theme/ng_perf.dart';

/// The adaptive ambient bloom: two soft radial gradients in the focused art's accent colour behind the content
/// (S4: an upper-right ellipse 70 x 52% at 68% / 12% at .19, a left-edge ellipse 42 x 40% at 8% / 36% at .09).
/// A colour change crossfades over 450 ms. The fade drives only the painter (no widget rebuilds), and an unchanged
/// colour paints nothing new.
class NgAmbientBloom extends StatefulWidget {
  const NgAmbientBloom({super.key, this.accent});

  /// Replaces [NgAccent.color] (tests).
  final ValueListenable<Color>? accent;

  @override
  State<NgAmbientBloom> createState() => _NgAmbientBloomState();
}

class _NgAmbientBloomState extends State<NgAmbientBloom> with SingleTickerProviderStateMixin {
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: NgPerf.reduced ? const Duration(milliseconds: 150) : NgObsidian.bloomFade,
  );
  late ValueListenable<Color> _source;
  late Color _from;
  late Color _to;

  @override
  void initState() {
    super.initState();
    _source = widget.accent ?? NgAccent.color;
    _from = _to = _source.value;
    _source.addListener(_changed);
  }

  @override
  void dispose() {
    _source.removeListener(_changed);
    _fade.dispose();
    super.dispose();
  }

  void _changed() {
    final next = _source.value;
    if (next == _to) return;
    _from = Color.lerp(_from, _to, Curves.ease.transform(_fade.value)) ?? _to;
    _to = next;
    _fade.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: NgBloomPainter(
            fade: _fade,
            from: () => _from,
            to: () => _to,
          ),
        ),
      ),
    );
  }
}

class NgBloomPainter extends CustomPainter {
  NgBloomPainter({required this.fade, required this.from, required this.to}) : super(repaint: fade);

  final Animation<double> fade;
  final Color Function() from;
  final Color Function() to;

  /// The colour on screen now (a lerp of the two over the ease curve).
  Color get current => Color.lerp(from(), to(), Curves.ease.transform(fade.value)) ?? to();

  @override
  void paint(Canvas canvas, Size size) {
    final c = current;
    _ellipse(canvas, size, c.withValues(alpha: 0.19), 0.68, 0.12, 0.70, 0.52, 0.68);
    _ellipse(canvas, size, c.withValues(alpha: 0.09), 0.08, 0.36, 0.42, 0.40, 0.72);
  }

  /// CSS `radial-gradient(ellipse W% H% at X% Y%, colour, transparent T%)`: radii are fractions of the box and the
  /// colour is gone at [stop] of the radius. Smoothed with a few eased stops so it does not band.
  static void _ellipse(Canvas canvas, Size size, Color c, double cx, double cy, double rx, double ry, double stop) {
    final rect = Rect.fromCenter(
      center: Offset(size.width * cx, size.height * cy),
      width: size.width * rx * 2,
      height: size.height * ry * 2,
    );
    const n = 8;
    final colors = <Color>[], stops = <double>[];
    for (var i = 0; i <= n; i++) {
      final f = i / n;
      final fall = 1 - f * f * (3 - 2 * f);
      colors.add(c.withValues(alpha: c.a * fall));
      stops.add(f * stop);
    }
    colors.add(c.withValues(alpha: 0));
    stops.add(1);
    final paint = Paint()
      ..shader = ui.Gradient.radial(
        rect.center,
        rect.width / 2,
        colors,
        stops,
        TileMode.clamp,
        Float64List.fromList((Matrix4.identity()
              ..translateByDouble(rect.center.dx, rect.center.dy, 0, 1)
              ..scaleByDouble(1, rect.height / rect.width, 1, 1)
              ..translateByDouble(-rect.center.dx, -rect.center.dy, 0, 1))
            .storage),
      );
    canvas.drawRect(Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(NgBloomPainter old) => old.fade != fade;
}

/// The focus ring of a card (S4 section D): a [gap] of canvas colour just outside the art, then a [width] ring of
/// white at 92%, both following the card's corner radius. Drawn outside the card's box, so the art never bleeds into
/// the outline. Used on a focused card through [NgCardFrame].
class NgFocusRingPainter extends CustomPainter {
  const NgFocusRingPainter({
    required this.radius,
    this.width = NgObsidian.focusRingWidth,
    this.gap = NgObsidian.focusRingGap,
    this.ring = const Color(0xEBFFFFFF),
    this.gapColor = NgObsidian.canvas,
  });

  final double radius;
  final double width;
  final double gap;
  final Color ring;
  final Color gapColor;

  @override
  void paint(Canvas canvas, Size size) {
    final art = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius));
    final gapOuter = art.inflate(gap);
    final ringOuter = gapOuter.inflate(width);
    canvas.drawDRRect(gapOuter, art, Paint()..color = gapColor);
    canvas.drawDRRect(ringOuter, gapOuter, Paint()..color = ring);
  }

  @override
  bool shouldRepaint(NgFocusRingPainter old) =>
      old.radius != radius || old.width != width || old.gap != gap || old.ring != ring || old.gapColor != gapColor;
}

/// The diagonal glass sheen over a focused card's top-left corner (135 degrees, 22% white fading out by 56%).
class NgCardSheen extends StatelessWidget {
  const NgCardSheen({super.key});

  @override
  Widget build(BuildContext context) => const IgnorePointer(
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0x4DFFFFFF), Color(0x1AFFFFFF), Color(0x00FFFFFF)],
          stops: [0, 0.26, 0.52],
        ),
      ),
    ),
  );
}

/// Drives a slow drift (28 s, scale 1.0 to 1.045 with a slight translation, ease in and out, back and forth) as
/// one transform. Updates ~12 times a second, not per frame, so the art is not re-rastered at 60 fps; [paused] stops
/// it (page scrolled away). [NgObsidian.drift] false holds it still.
class NgKenBurns extends StatefulWidget {
  const NgKenBurns({super.key, required this.child, this.paused = false});

  final Widget child;
  final bool paused;

  /// The drift at [t] (0 to 1 of one 28 s cycle): scale and translation as fractions of the box.
  static ({double scale, double dx, double dy}) at(double t) {
    final e = 0.5 - 0.5 * math.cos(t * 2 * math.pi); // 0 -> 1 -> 0, eased at both ends
    return (scale: 1 + (NgObsidian.kenBurnsScale - 1) * e, dx: -0.009 * e, dy: -0.006 * e);
  }

  @override
  State<NgKenBurns> createState() => _NgKenBurnsState();
}

class _NgKenBurnsState extends State<NgKenBurns> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: NgObsidian.kenBurns);
  final ValueNotifier<double> _t = ValueNotifier(0);
  int _lastStep = -1;

  @override
  void initState() {
    super.initState();
    _c.addListener(() {
      final step = (_c.value * 336).floor(); // 28 s * 12 per second
      if (step == _lastStep) return;
      _lastStep = step;
      _t.value = _c.value;
    });
    _sync();
  }

  @override
  void didUpdateWidget(NgKenBurns old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (NgObsidian.drift && !widget.paused) {
      if (!_c.isAnimating) _c.repeat();
    } else {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final child = RepaintBoundary(child: widget.child);
    if (!NgObsidian.drift) return child;
    return ValueListenableBuilder<double>(
      valueListenable: _t,
      child: child,
      builder: (context, t, child) {
        final d = NgKenBurns.at(t);
        return LayoutBuilder(
          builder: (context, c) => Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..translateByDouble(d.dx * c.maxWidth, d.dy * c.maxHeight, 0, 1)
              ..scaleByDouble(d.scale, d.scale, 1, 1),
            child: child,
          ),
        );
      },
    );
  }
}
