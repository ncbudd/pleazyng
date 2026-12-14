import 'dart:async';

import 'package:flutter/material.dart';

import '../debug/ng_legacy_detector.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../theme/ng_tokens.dart';

/// The clock (S3-SPEC §2): 13/18 600 t1, tabular, right edge at x 912, y 27, with the soft text shadow. Updates
/// on the minute; [debugNow] pins it for goldens.
class NgClock extends StatefulWidget {
  const NgClock({super.key});

  static DateTime Function()? debugNow;

  @override
  State<NgClock> createState() => _NgClockState();
}

class _NgClockState extends State<NgClock> {
  Timer? _timer;

  DateTime get _now => (NgClock.debugNow ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  void _schedule() {
    if (NgClock.debugNow != null) return;
    final now = _now;
    _timer = Timer(Duration(seconds: 60 - now.second), () {
      if (!mounted) return;
      setState(() {});
      _schedule();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final now = TimeOfDay.fromDateTime(_now);
    final text = MaterialLocalizations.of(
      context,
    ).formatTimeOfDay(now, alwaysUse24HourFormat: MediaQuery.maybeAlwaysUse24HourFormatOf(context) ?? false);
    return RepaintBoundary(
      child: Text(
        text,
        maxLines: 1,
        softWrap: false,
        style: NgKit.text(13, 18, tokens.textPrimary, weight: FontWeight.w600, tabular: true).copyWith(
          shadows: const [Shadow(color: Color(0xBF000000), blurRadius: 8, offset: Offset(0, 1))],
        ),
      ),
    );
  }
}

/// The product name (a brand, never translated).
const String ngAppName = 'Pleazyng';

/// The plex.tv link address (an address, never translated).
const String ngPlexLinkAddress = 'plex.tv/link';

/// The large brand line of the welcome and starting pages: mark 46 and the name 46/48 700, 14 apart.
class NgBigBrand extends StatelessWidget {
  const NgBigBrand({super.key});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const NgBrandMark(size: 46),
      const SizedBox(width: 14),
      Text(
        ngAppName,
        style: NgKit.text(
          46,
          48,
          NgTokens.of(context).textPrimary,
          weight: FontWeight.w700,
        ).copyWith(letterSpacing: -0.46),
      ),
    ],
  );
}

/// The Pleazyng mark: the app's bundled art at [size].
class NgBrandMark extends StatelessWidget {
  const NgBrandMark({super.key, this.size = 24});

  final double size;

  // The app icon has a margin around the mark: the mark spans x 119 to 963 and y 52 to 953 of 1024. The mark
  // is drawn [size] tall and centred, like the boards' cropped mark.
  @override
  Widget build(BuildContext context) {
    final k = size / 901;
    return SizedBox.square(
      dimension: size,
      child: ClipRect(
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: size / 2 - 541 * k,
              top: -52 * k,
              width: 1024 * k,
              height: 1024 * k,
              child: Image.asset(
                'assets/pleazyng.webp',
                filterQuality: FilterQuality.medium,
                errorBuilder: (context, error, stack) => const SizedBox.shrink(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The brand line on onboarding pages: mark 24 + "Pleazyng" 16/700, 9 apart, at (48, 27).
class NgBrandLine extends StatelessWidget {
  const NgBrandLine({super.key});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const NgBrandMark(),
      const SizedBox(width: 9),
      Text(ngAppName, style: NgKit.text(16, 20, NgTokens.of(context).textPrimary, weight: FontWeight.w700)),
    ],
  );
}

/// A full-width onboarding page (S3-SPEC §3): the plain vignette, no rail, the brand line at (48, 27) unless
/// [brand] is false, the clock right at x 912, the page [title] 30/36 at (48, [titleTop]) with an optional [sub]
/// line 14/20 t2 38 below, the hint line at (48, 493) and an optional [trailing] note right at x 912 on it. The
/// [children] are positioned in the 960 x 540 page (use [Positioned]).
class NgOnbPage extends StatelessWidget {
  const NgOnbPage({
    super.key,
    required this.name,
    this.title,
    this.sub,
    this.titleTop = 84,
    this.brand = true,
    this.clock = true,
    this.hints = const [],
    this.brightHints = false,
    this.trailing,
    this.children = const [],
    this.background,
  });

  /// The surface name the legacy detector reports.
  final String name;
  final String? title;
  final String? sub;
  final double titleTop;
  final bool brand;

  /// The clock at the top right (off on the starting page).
  final bool clock;
  final List<NgHint> hints;

  /// Footer hints one step brighter (profile picker).
  final bool brightHints;
  final String? trailing;
  final List<Widget> children;

  /// Drawn over the vignette, under everything else (frosted art on the profiles page).
  final Widget? background;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    // Opened from the settings page (right of the rail), the page still covers the whole screen.
    return NgFullScreen(
      child: NgSurface(
        name: name,
        child: Material(
          type: MaterialType.transparency,
          // A flat page: a full-screen gradient bands on TVs.
          child: ColoredBox(
            color: tokens.base,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final canvas = ngCanvasOf(constraints);
                return SizedBox(
                  width: canvas.width,
                  height: canvas.height,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      if (background != null) Positioned.fill(child: background!),
                      if (brand) const Positioned(left: 48, top: 27, child: NgBrandLine()),
                      if (clock) const Positioned(right: 48, top: 27, child: NgClock()),
                      if (title != null)
                        Positioned(
                          left: 48,
                          top: titleTop,
                          right: 48,
                          child: Text(
                            title!,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: NgKit.text(26, 32, tokens.textPrimary, weight: FontWeight.w700),
                          ),
                        ),
                      if (sub != null)
                        Positioned(
                          left: 48,
                          top: titleTop + 38,
                          right: 48,
                          child: Text(
                            sub!,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: NgKit.text(14, 20, tokens.textSecondary),
                          ),
                        ),
                      ...children,
                      if (hints.isNotEmpty)
                        Positioned(
                          left: 48,
                          top: canvas.height - 46,
                          child: NgKeyHints(hints, bright: brightHints),
                        ),
                      if (trailing != null)
                        Positioned(
                          right: 48,
                          top: canvas.height - 47,
                          child: Text(
                            trailing!,
                            style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w500, tabular: true),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// The page canvas: the space the TV root gives (1200 x 675 at the app's 0.8 scale, 960 x 540 in board goldens),
/// or the S3 board size when unbounded. Sizes and left/top positions keep the S3 numbers; anything that sits on the
/// right or bottom edge is placed from this.
Size ngCanvasOf(BoxConstraints constraints) => Size(
  constraints.hasBoundedWidth ? constraints.maxWidth : 960,
  constraints.hasBoundedHeight ? constraints.maxHeight : 540,
);
