import 'package:flutter/widgets.dart';

import '../theme/ng_accent.dart';
import '../theme/ng_obsidian.dart';
import '../theme/ng_tokens.dart';
import 'ng_glass.dart';

/// The library header's segmented tab bar (S4): one liquid-glass capsule holding the tabs, with a glass pill that
/// slides (spring, 320 ms) under the chosen tab. Focus stays with the tabs themselves: [itemBuilder] builds each
/// focusable tab at the width the bar gives it ([NgSegmentLabel] draws the label and the focus state).
class NgGlassTabBar extends StatelessWidget {
  const NgGlassTabBar({super.key, required this.labels, required this.chosen, required this.itemBuilder});

  final List<String> labels;
  final int chosen;
  final Widget Function(BuildContext context, int index, double width) itemBuilder;

  static const double height = 38;
  static const double inset = 4;
  static const double segmentPadding = 16;

  /// 18 px outer and 13 px inner at the 1920 mockup, at 0.625.
  static const double outerRadius = 11.25;
  static const double innerRadius = 8.125;

  /// The width of each tab: its label at the heaviest weight plus padding, so the bar never reflows on focus.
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

  /// The left edge of tab [index] inside the bar.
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
    final total = widths.fold<double>(0, (a, b) => a + b) + inset * 2;
    final pillIndex = chosen.clamp(0, labels.length - 1);
    return SizedBox(
      width: total,
      height: height,
      child: NgGlass(
        chip: true,
        borderRadius: BorderRadius.circular(outerRadius),
        child: Stack(
          children: [
            AnimatedPositioned(
              key: const ValueKey('ng-tab-slider'),
              duration: const Duration(milliseconds: 320),
              curve: NgObsidian.spring,
              left: offsetOf(widths, pillIndex),
              top: inset,
              width: widths[pillIndex],
              height: height - inset * 2,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(innerRadius),
                  color: const Color(0x29FFFFFF),
                  border: Border.all(color: const Color(0x2EFFFFFF)),
                  boxShadow: const [BoxShadow(color: Color(0x59000000), blurRadius: 10, offset: Offset(0, 3))],
                ),
              ),
            ),
            Positioned(
              left: inset,
              top: inset,
              height: height - inset * 2,
              child: Row(
                children: [
                  for (var i = 0; i < labels.length; i++) itemBuilder(context, i, widths[i]),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One tab of [NgGlassTabBar]: a centred label; the chosen tab is bright (its pill is the bar's slider), a focused
/// tab is translucent glass (white 16%) with a white ring and an accent glow.
class NgSegmentLabel extends StatelessWidget {
  const NgSegmentLabel({super.key, required this.label, required this.width, required this.focused, required this.chosen});

  final String label;
  final double width;
  final bool focused;
  final bool chosen;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final color = focused || chosen ? NgObsidian.platinumBright : const Color(0xFFCBD5E1);
    final h = NgGlassTabBar.height - NgGlassTabBar.inset * 2;
    Widget body(Color accent) => AnimatedContainer(
      duration: tokens.focusMove,
      curve: NgObsidian.spring,
      width: width,
      height: h,
      alignment: Alignment.center,
      // Focus: translucent white 16%, a 2 px (1.25 dp) white 92% ring with a canvas gap inside it, a soft accent glow.
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(NgGlassTabBar.innerRadius),
        color: focused ? const Color(0x29FFFFFF) : const Color(0x00000000),
        border: focused ? Border.all(color: const Color(0xEBFFFFFF), width: 1.25) : null,
        boxShadow: focused ? [BoxShadow(color: accent.withValues(alpha: 0.4), blurRadius: 16, spreadRadius: -2)] : null,
      ),
      foregroundDecoration: focused
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(NgGlassTabBar.innerRadius - 1.25),
              border: Border.all(color: NgObsidian.canvas.withValues(alpha: 0.55), width: 1),
            )
          : null,
      child: Text(
        label,
        maxLines: 1,
        softWrap: false,
        style: tokens.tabLabel(color, focused: focused, chosen: chosen).copyWith(
          fontWeight: focused ? FontWeight.w700 : FontWeight.w600,
        ),
      ),
    );
    return focused
        ? ValueListenableBuilder<Color>(valueListenable: NgAccent.color, builder: (context, accent, _) => body(accent))
        : body(NgAccent.color.value);
  }
}
