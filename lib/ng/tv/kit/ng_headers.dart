import 'package:flutter/widgets.dart';

import '../../../i18n/strings.g.dart';
import '../theme/ng_tokens.dart';
import 'ng_kit_theme.dart';

/// A page title 26/32 700 with an optional quiet [count] (13/500 t3) on its baseline (S3-KIT §2.17).
class NgPageTitle extends StatelessWidget {
  const NgPageTitle(this.title, {super.key, this.count, this.size = 26, this.lineHeight = 32});

  final String title;
  final String? count;
  final double size;
  final double lineHeight;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          title,
          maxLines: 1,
          softWrap: false,
          style: NgKit.text(size, lineHeight, tokens.textPrimary, weight: FontWeight.w700),
        ),
        if (count != null) ...[
          const SizedBox(width: 12),
          Text(count!, style: NgKit.text(13, 18, tokens.textTertiary, weight: FontWeight.w500, tabular: true)),
        ],
      ],
    );
  }
}

/// A row title 16/20 600 with an optional count (12/500 t3, 8 after).
class NgRowTitle extends StatelessWidget {
  const NgRowTitle(this.title, {super.key, this.count});

  final String title;
  final String? count;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          title,
          maxLines: 1,
          softWrap: false,
          style: NgKit.text(16, 20, tokens.textPrimary, weight: FontWeight.w600),
        ),
        if (count != null) ...[
          const SizedBox(width: 8),
          Text(count!, style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w500, tabular: true)),
        ],
      ],
    );
  }
}

/// A group label 12/16 600 t3 (20 above its rows).
class NgGroupLabel extends StatelessWidget {
  const NgGroupLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    maxLines: 1,
    softWrap: false,
    style: NgKit.text(12, 16, NgTokens.of(context).textTertiary, weight: FontWeight.w600),
  );
}

/// A panel title 20/26 700.
class NgPanelTitle extends StatelessWidget {
  const NgPanelTitle(this.text, {super.key, this.size = 20, this.lineHeight = 26});

  final String text;
  final double size;
  final double lineHeight;

  @override
  Widget build(BuildContext context) => Text(
    text,
    maxLines: 1,
    softWrap: false,
    overflow: TextOverflow.ellipsis,
    style: NgKit.text(size, lineHeight, NgTokens.of(context).textPrimary, weight: FontWeight.w700),
  );
}

/// One key hint: the key name in an 18 tall outlined cap, then a verb phrase (12/500 t3).
typedef NgHint = (String key, String text);

/// The usual sheet hint: Back closes.
List<NgHint> ngBackCloses() => [(t.ng.s3.kit.keyBack, t.ng.s3.kit.closes)];

/// A key-hint line (S3-KIT §2.18): up to three [hints], each a key cap followed by its verb phrase.
class NgKeyHints extends StatelessWidget {
  const NgKeyHints(this.hints, {super.key, this.bright = false});

  final List<NgHint> hints;

  /// Hint words in t2 instead of t3.
  final bool bright;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final style = NgKit.text(12, 16, bright ? tokens.textSecondary : tokens.textTertiary, weight: FontWeight.w500);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < hints.length; i++) ...[
          if (i > 0) const SizedBox(width: 20),
          NgBox(
            height: 18,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: ShapeDecoration(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(5),
                side: const BorderSide(color: Color(0x4DF6EFE7)),
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              hints[i].$1,
              style: style.copyWith(color: tokens.textSecondary, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(width: 6),
          Text(hints[i].$2, maxLines: 1, softWrap: false, style: style),
        ],
      ],
    );
  }
}

/// A coach tip (S3-KIT §2.18): an opaque chip bubble with a small arrow, 12/500 t1. Never focusable.
class NgCoachTip extends StatelessWidget {
  const NgCoachTip(this.text, {super.key, this.arrowLeft = 18, this.above = false});

  final String text;
  final double arrowLeft;
  final bool above;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final bubble = NgBox(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: ShapeDecoration(
        color: NgKit.opaqueChip,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: Color(0x24F6EFE7)),
        ),
        shadows: [NgKit.cssShadow(0, 10, 24, const Color(0x80000000))],
      ),
      child: Text(
        text,
        maxLines: 1,
        softWrap: false,
        style: NgKit.text(12, 16, tokens.textPrimary, weight: FontWeight.w500),
      ),
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        bubble,
        Positioned(
          left: arrowLeft,
          top: above ? null : -4,
          bottom: above ? -4 : null,
          child: Transform.rotate(angle: 0.785398, child: Container(width: 9, height: 9, color: NgKit.opaqueChip)),
        ),
      ],
    );
  }
}

/// The 3 dp scroll thumb of a list in a pane or sheet: t1 at .38 on a .10 track; not focusable.
class NgScrollThumb extends StatelessWidget {
  const NgScrollThumb({super.key, required this.height, required this.start, required this.fraction});

  final double height;

  /// Where the thumb starts and how much of the track it covers (0 to 1).
  final double start;
  final double fraction;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 3,
    height: height,
    child: Stack(
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(color: const Color(0x1AF6EFE7), borderRadius: BorderRadius.circular(2)),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: height * start.clamp(0.0, 1.0),
          height: height * fraction.clamp(0.0, 1.0),
          child: DecoratedBox(
            decoration: BoxDecoration(color: const Color(0x61F6EFE7), borderRadius: BorderRadius.circular(2)),
          ),
        ),
      ],
    ),
  );
}

/// Hero pager marks (14 x 3, 5 apart); the [current] one in t1, the rest at .38.
class NgPagerMarks extends StatelessWidget {
  const NgPagerMarks({super.key, required this.count, required this.current});

  final int count;
  final int current;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 0; i < count; i++)
        Container(
          margin: const EdgeInsets.only(right: 5),
          width: 14,
          height: 3,
          decoration: BoxDecoration(
            color: i == current ? NgTokens.of(context).textPrimary : const Color(0x61F6EFE7),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
    ],
  );
}

/// A fade laid over the clipped edge of a list, from [color] to transparent ([up]: fading towards the top).
class NgEdgeFade extends StatelessWidget {
  const NgEdgeFade({super.key, required this.color, this.up = false});

  final Color color;
  final bool up;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: up ? Alignment.topCenter : Alignment.bottomCenter,
          end: up ? Alignment.bottomCenter : Alignment.topCenter,
          colors: [color, color.withValues(alpha: 0)],
        ),
      ),
    ),
  );
}
