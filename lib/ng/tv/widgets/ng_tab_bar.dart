import 'package:flutter/widgets.dart';

import '../kit/ng_capsule.dart';
import '../theme/ng_tokens.dart';

/// The library header's tab strip (S5): quiet text tabs on the page, no container. The chosen tab is white 600 with a
/// 1.6 dp underline; the others are 58% white; a focused tab turns white (#F5F7FA) with ink text at scale 1.03.
/// Focus stays with the tabs themselves: [itemBuilder] builds each focusable tab at the width the strip gives it
/// ([NgSegmentLabel] draws the label and the focus state).
class NgGlassTabBar extends StatelessWidget {
  const NgGlassTabBar({super.key, required this.labels, required this.chosen, required this.itemBuilder});

  final List<String> labels;
  final int chosen;
  final Widget Function(BuildContext context, int index, double width) itemBuilder;

  static const double height = 28;

  /// The strip no longer has an outer inset; kept at 0 for callers that add it to a width.
  static const double inset = 0;

  /// 12 px of tab padding (7.5 dp) and half of the 28 px gap between tabs (8.75 dp) on each side.
  static const double tabPadding = 7.5;
  static const double tabGap = 17.5;
  static const double segmentPadding = tabPadding + tabGap / 2;

  /// Kept for older call sites.
  static const double outerRadius = 5;
  static const double innerRadius = 5;

  /// The width of each tab: its label at the heaviest weight plus padding, so the strip never reflows on focus.
  static List<double> widthsFor(List<String> labels, NgTokens tokens) {
    final style = tokens.tabLabel(tokens.textPrimary, focused: true, chosen: true);
    return [
      for (final label in labels)
        () {
          final painter = TextPainter(
            text: TextSpan(text: label, style: style),
            textDirection: TextDirection.ltr,
            maxLines: 1,
          )..layout();
          final width = painter.width;
          painter.dispose();
          return width.ceilToDouble() + segmentPadding * 2;
        }(),
    ];
  }

  /// The left edge of tab [index] inside the strip.
  static double offsetOf(List<double> widths, int index) {
    var x = inset;
    for (var i = 0; i < index; i++) {
      x += widths[i];
    }
    return x;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final widths = widthsFor(labels, tokens);
    final total = widths.fold<double>(0, (a, b) => a + b);
    return SizedBox(
      width: total,
      height: height,
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++) itemBuilder(context, i, widths[i]),
        ],
      ),
    );
  }
}

/// One tab of [NgGlassTabBar] (S5).
class NgSegmentLabel extends StatelessWidget {
  const NgSegmentLabel({super.key, required this.label, required this.width, required this.focused, required this.chosen});

  final String label;
  final double width;
  final bool focused;
  final bool chosen;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final color = focused
        ? NgCapsule.ink
        : chosen
        ? const Color(0xFFFFFFFF)
        : const Color(0x94F3F5F8);
    return SizedBox(
      width: width,
      height: NgGlassTabBar.height,
      child: Center(
        child: AnimatedScale(
          scale: focused ? 1.03 : 1,
          duration: tokens.focusMove,
          curve: const Cubic(0.22, 1, 0.36, 1),
          child: Container(
            width: width - NgGlassTabBar.tabGap,
            height: NgGlassTabBar.height,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: focused ? NgCapsule.focusFill : null,
              borderRadius: BorderRadius.circular(5),
              boxShadow: focused
                  ? const [BoxShadow(color: Color(0x8C000000), blurRadius: 14, offset: Offset(0, 6), spreadRadius: -2)]
                  : null,
            ),
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  style: tokens
                      .tabLabel(color, focused: focused, chosen: chosen)
                      .copyWith(
                        fontWeight: focused || chosen ? FontWeight.w600 : FontWeight.w500,
                        shadows: focused
                            ? null
                            : const [Shadow(color: Color(0xCC000000), blurRadius: 6, offset: Offset(0, 1))],
                      ),
                ),
                if (chosen && !focused)
                  Positioned(
                    left: NgGlassTabBar.tabPadding,
                    right: NgGlassTabBar.tabPadding,
                    bottom: 1,
                    child: Container(
                      height: 1.6,
                      decoration: BoxDecoration(
                        color: NgCapsule.focusFill,
                        borderRadius: BorderRadius.circular(1),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
