import 'package:flutter/widgets.dart';

import '../theme/ng_tokens.dart';
import 'ng_buttons.dart';
import 'ng_glyph.dart';
import 'ng_kit_theme.dart';

/// The spinner (S3-KIT §2.13): a 3 dp apricot arc (28% of the circle) on a .18 track, 900 ms a turn; sizes 20 in
/// rows, 28 in pills, tiles and dialogs, 44 for a page. With reduced motion the arc pulses instead. Goldens pass
/// [frozen] to draw the board's resting angle.
class NgSpinner extends StatefulWidget {
  const NgSpinner({super.key, this.size = 28, this.frozen = false});

  final double size;
  final bool frozen;

  @override
  State<NgSpinner> createState() => _NgSpinnerState();
}

class _NgSpinnerState extends State<NgSpinner> with SingleTickerProviderStateMixin {
  late final AnimationController _turn = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.frozen || NgKit.debugFreezeMotion) {
      _turn.stop();
    } else if (!_turn.isAnimating) {
      _turn.repeat();
    }
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final stroke = widget.size >= 28 ? 3.0 : 2.5;
    return SizedBox.square(
      dimension: widget.size,
      child: AnimatedBuilder(
        animation: _turn,
        builder: (context, _) => CustomPaint(
          painter: NgArcPainter(
            color: NgTokens.of(context).accent,
            stroke: stroke,
            turn: reduce || widget.frozen || NgKit.debugFreezeMotion ? 0 : _turn.value,
            opacity: reduce && !widget.frozen && !NgKit.debugFreezeMotion
                ? 0.5 + 0.5 * (1 - (2 * _turn.value - 1).abs())
                : 1,
          ),
        ),
      ),
    );
  }
}

/// A progress bar of unknown length: a 28% bar travelling across in 1.2 s.
class NgIndeterminateBar extends StatefulWidget {
  const NgIndeterminateBar({super.key, this.frozenStart});

  /// Draws the bar at this start (goldens).
  final double? frozenStart;

  @override
  State<NgIndeterminateBar> createState() => _NgIndeterminateBarState();
}

class _NgIndeterminateBarState extends State<NgIndeterminateBar> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));

  @override
  void initState() {
    super.initState();
    if (widget.frozenStart == null && !NgKit.debugFreezeMotion) _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (context, _) => NgBar(
      fraction: .28,
      start: widget.frozenStart ?? (NgKit.debugFreezeMotion ? .3 : _c.value * 1.28 - .28).clamp(0.0, .72),
    ),
  );
}

/// A skeleton shape (S3-KIT §2.13): the real part's shape in the skeleton tone with one soft band drifting
/// across every 1.6 s (also with reduced motion). Not focusable.
class NgSkeleton extends StatefulWidget {
  const NgSkeleton({super.key, required this.width, required this.height, this.radius = 10, this.frozen = false});

  /// Poster 10, landscape 12, row 12, text bar (10 tall) 5.
  final double width;
  final double height;
  final double radius;
  final bool frozen;

  /// A text bar: 10 tall, radius 5.
  const NgSkeleton.text({super.key, required this.width, this.frozen = false}) : height = 10, radius = 5;

  @override
  State<NgSkeleton> createState() => _NgSkeletonState();
}

class _NgSkeletonState extends State<NgSkeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  @override
  void initState() {
    super.initState();
    if (!widget.frozen && !NgKit.debugFreezeMotion) _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (context, _) {
      // The board's frozen look: linear-gradient(100deg, #201C19 0%, #2A2420 45%, #201C19 90%).
      final shift = widget.frozen || NgKit.debugFreezeMotion ? 0.0 : (_c.value - 0.5) * 2;
      return Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(widget.radius),
          gradient: LinearGradient(
            begin: Alignment(-1 + shift, -0.18),
            end: Alignment(1 + shift, 0.18),
            colors: const [NgKit.skeleton, NgKit.skeletonBand, NgKit.skeleton, NgKit.skeleton],
            stops: const [0, .45, .9, 1],
          ),
        ),
      );
    },
  );
}

/// A busy row end or inline status: a spinner then a verb ("Checking…").
class NgBusyLine extends StatelessWidget {
  const NgBusyLine({super.key, required this.text, this.size = 16, this.frozen = false, this.style, this.gap = 7});

  final String text;
  final double size;
  final double gap;
  final bool frozen;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      NgSpinner(size: size, frozen: frozen),
      SizedBox(width: gap),
      Flexible(
        child: Text(
          text,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          style: style ?? NgKit.text(12, 16, NgTokens.of(context).textTertiary, weight: FontWeight.w500, tabular: true),
        ),
      ),
    ],
  );
}

/// A state line with a leading glyph: a tick in sage ("Signed in as Alex"), an alert in coral or amber.
class NgStatusLine extends StatelessWidget {
  const NgStatusLine({
    super.key,
    required this.icon,
    required this.text,
    required this.color,
    this.style,
    this.size = 16,
  });

  final String icon;
  final String text;
  final Color color;
  final TextStyle? style;
  final double size;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      NgGlyph(icon, size: size, color: color),
      const SizedBox(width: 7),
      Flexible(
        child: Text(
          text,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          style: style ?? NgKit.text(14, 20, NgTokens.of(context).textPrimary, weight: FontWeight.w500),
        ),
      ),
    ],
  );
}
