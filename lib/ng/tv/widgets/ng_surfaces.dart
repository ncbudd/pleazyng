import 'package:flutter/material.dart';

import '../../../utils/initials_palette.dart';
import '../../../widgets/app_icon.dart';
import '../theme/ng_tokens.dart';

/// Small presentational pieces of the TV UI. Logic never paints; it hands these a state (focused, current, chosen)
/// and they draw it from [NgTokens] (focus from [NgTokens.focus]), so the visual design can change here without
/// touching behaviour (S2-SPEC §2).

/// An action pill (Play, Details, Search Movies): the rest fill with a 1 dp inner line; focused, the focus set's
/// tint over the rest fill, a ring just outside the shape, bolder text, an apricot icon, a small scale and a lift.
class NgPillButton extends StatelessWidget {
  const NgPillButton({
    super.key,
    required this.label,
    required this.focused,
    this.icon,
    this.iconFill = 1,
    this.overArt = false,
    this.growFrom = Alignment.centerLeft,
    this.solid = false,
  });

  final String label;
  final bool focused;
  final IconData? icon;

  /// 1 for solid glyphs (Play), 0 for line glyphs (Details' info mark).
  final double iconFill;

  /// Over a picture the rest fill is a little stronger (.13).
  final bool overArt;

  /// The edge a focused pill grows from (S3: the left edge; the right edge in a right-aligned row).
  final Alignment growFrom;

  /// The rest fill over an opaque page base, so the pill reads on any art behind it (R8 L5).
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final focus = tokens.focus;
    final foreground = focused ? focus.onFill : tokens.textPrimary;
    final translucent = overArt ? tokens.restFillOverArt : tokens.restFill;
    final rest = solid ? Color.alphaBlend(translucent, tokens.base) : translucent;
    return AnimatedScale(
      scale: focused ? focus.buttonScale : 1,
      alignment: growFrom,
      duration: tokens.focusMove,
      curve: const Cubic(0.2, 0, 0, 1),
      child: Container(
        height: tokens.buttonHeight,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: ShapeDecoration(
          color: focused ? Color.alphaBlend(focus.fill, Color.alphaBlend(translucent, tokens.base)) : rest,
          // No lift shadow on pills (12-10: it read as a dark square box behind the ring on the TV).
          shape: StadiumBorder(side: focused ? focus.outsideRing : BorderSide(color: tokens.innerLine)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              AppIcon(icon, size: 16, color: focused ? focus.iconOnFill : foreground, fill: iconFill),
              if (label.isNotEmpty) const SizedBox(width: 7),
            ],
            // An empty label is an icon-only pill (the library's compact pills).
            if (label.isNotEmpty) Text(label, style: tokens.buttonLabel(foreground, focused: focused)),
          ],
        ),
      ),
    );
  }
}

/// Whether the row a card sits in holds focus, so its other cards dim (S2: row-mates at 68%).
///
/// Wrap one horizontal row (a Home row, one line of a grid) in [NgDimRow]; cards read [NgDimRow.of].
class NgDimRow extends StatefulWidget {
  const NgDimRow({super.key, required this.child});

  final Widget child;

  /// Whether focus is inside the nearest row; false when there is none.
  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_NgDimRowScope>()?.notifier?.value ?? false;

  @override
  State<NgDimRow> createState() => _NgDimRowState();
}

class _NgDimRowState extends State<NgDimRow> {
  final ValueNotifier<bool> _focused = ValueNotifier(false);

  @override
  void dispose() {
    _focused.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onFocusChange: (value) => _focused.value = value,
    child: _NgDimRowScope(notifier: _focused, child: widget.child),
  );
}

class _NgDimRowScope extends InheritedNotifier<ValueNotifier<bool>> {
  const _NgDimRowScope({required super.notifier, required super.child});
}

/// The frame of a card: rounded art; focused, a ring just outside the shape with a dark keyline just inside it
/// over the art's edge, a small scale and a black lift. [dimmed] lays black over the art so it reads at the focus
/// set's row-mate brightness.
class NgCardFrame extends StatelessWidget {
  const NgCardFrame({
    super.key,
    required this.size,
    required this.radius,
    required this.focused,
    required this.child,
    this.dimmed = false,
    this.landscape = false,
  });

  final Size size;
  final double radius;
  final bool focused;
  final bool dimmed;

  /// Landscape cards scale less ([NgFocusStyle.landscapeCardScale]).
  final bool landscape;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final focus = tokens.focus;
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));
    final dim = (1 - focus.rowMateBrightness).clamp(0.0, 1.0);
    return AnimatedScale(
      scale: focused ? (landscape ? focus.landscapeCardScale : focus.cardScale) : 1,
      duration: tokens.focusMove,
      curve: const Cubic(0.2, 0, 0, 1),
      child: Container(
        width: size.width,
        height: size.height,
        decoration: ShapeDecoration(
          color: tokens.placeholder,
          shape: shape,
          shadows: focused ? [...focus.cardLift, ...focus.cardGlow] : const [],
        ),
        foregroundDecoration: focused && focus.cardRingWidth > 0
            ? ShapeDecoration(
                shape: shape.copyWith(
                  side: BorderSide(
                    color: focus.ring,
                    width: focus.cardRingWidth,
                    strokeAlign: BorderSide.strokeAlignOutside,
                  ),
                ),
              )
            : null,
        child: ClipPath(
          clipper: ShapeBorderClipper(shape: shape),
          child: Stack(
            fit: StackFit.expand,
            children: [
              child,
              if (dim > 0)
                IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: dimmed && !focused ? dim : 0,
                    duration: tokens.dim,
                    child: const ColoredBox(color: Color(0xFF000000)),
                  ),
                ),
              // A 1 dp inner line at 10% white keeps a dark poster's edge on the dark page (R3).
              if (!focused)
                IgnorePointer(
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      shape: shape.copyWith(side: const BorderSide(color: Color(0x1AFFFFFF), width: 1)),
                    ),
                  ),
                ),
              if (focused && focus.cardKeylineWidth > 0)
                IgnorePointer(
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      shape: shape.copyWith(
                        side: BorderSide(color: focus.cardKeyline, width: focus.cardKeylineWidth),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A thin progress bar laid along the bottom of a card's art.
class NgProgressBar extends StatelessWidget {
  const NgProgressBar({super.key, required this.fraction});

  final double fraction;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: SizedBox(
          height: 4,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // A dark track so the bar reads on bright art (Gemini review, Home).
              const ColoredBox(color: Color(0xB3000000)),
              FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: fraction.clamp(0.0, 1.0),
                child: ColoredBox(color: tokens.accent),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// An outlined format tag ([4K] [HDR] [DTS:X]): 11 dp in a 17 dp outline, radius 5.
class NgFormatTag extends StatelessWidget {
  const NgFormatTag({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    // No `alignment` here: an aligned Container fills the width it is given, which stretched the tag across
    // the spotlight on the Shield. The tag is as wide as its label.
    return Container(
      height: tokens.tagHeight,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: ShapeDecoration(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.chipRadius),
          side: BorderSide(color: tokens.textPrimary.withValues(alpha: 0.38)),
        ),
      ),
      child: Center(widthFactor: 1, child: Text(label, style: tokens.tag(tokens.textPrimary))),
    );
  }
}

/// One row of the rail or a panel: no fill at rest; focused, the focus set's tint with the ring drawn inside the
/// row (S2 choice 1c) and bolder text, no scale; the current page or chosen value gets the tonal fill.
class NgListRow extends StatelessWidget {
  const NgListRow({
    super.key,
    required this.focused,
    this.current = false,
    required this.label,
    this.icon,
    this.leading,
    this.trailing,
    this.showLabel = true,
    this.height = 32,
    this.scaleOnFocus = true,
  });

  final bool focused;
  final bool current;
  final String label;
  final IconData? icon;
  final Widget? leading;
  final Widget? trailing;
  final bool showLabel;
  final double height;

  /// Whether the focused row grows (off in the rail sheet, where the grown row shifted sideways; 12-10 review).
  final bool scaleOnFocus;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final focus = tokens.focus;
    final foreground = focused
        ? focus.onFill
        : current
        ? tokens.textPrimary
        : tokens.textBody;
    final radius = height >= 40 ? tokens.tallRowRadius : tokens.rowRadius;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: focused ? focus.ringSide : BorderSide.none,
    );
    return AnimatedScale(
      scale: focused && scaleOnFocus ? focus.rowScale : 1,
      duration: tokens.focusMove,
      child: Container(
        height: height,
        decoration: ShapeDecoration(
          color: focused
              ? Color.alphaBlend(focus.fill, tokens.panelSurface)
              : current
              ? tokens.currentFill
              : Colors.transparent,
          shape: shape,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 11),
        child: Row(
          children: [
            SizedBox(
              width: 20,
              child: Center(
                child:
                    leading ??
                    (icon == null ? null : AppIcon(icon, size: 16, color: focused ? focus.iconOnFill : foreground)),
              ),
            ),
            if (showLabel) ...[
              const SizedBox(width: 12),
              // R10: with a trailing widget the label takes its own width, so the trailing one (Switch profile) gets
              // the rest of the row instead of the label swallowing it.
              _labelSlot(
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  softWrap: false,
                  style: tokens.text(
                    14,
                    18,
                    foreground,
                    weight: focused
                        ? FontWeight.w700
                        : current
                        ? FontWeight.w600
                        : FontWeight.w500,
                  ),
                ),
              ),
            ],
            if (showLabel && trailing != null) ...[
              const SizedBox(width: 4),
              Expanded(
                child: Align(alignment: Alignment.centerRight, child: trailing),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _labelSlot(Widget text) => trailing == null ? Expanded(child: text) : Flexible(child: text);
}

/// A tab: text only at rest (t3 500); chosen, t1 600 with a 2 x 16 apricot bar under it; focused, the tint and an
/// outside ring at radius 8, bolder, no scale. [count] follows the label in the tertiary tone ("In Movies  7").
class NgTab extends StatelessWidget {
  const NgTab({
    super.key,
    required this.label,
    required this.focused,
    required this.chosen,
    this.count,
    this.pill = false,
  });

  final String label;
  final bool focused;
  final bool chosen;
  final String? count;

  /// The library tab group (R8 L4): the chosen tab is a filled pill whether or not it has focus, with no underline.
  final bool pill;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final focus = tokens.focus;
    final color = focused
        ? focus.onFill
        : chosen
        ? tokens.textPrimary
        : tokens.textTertiary;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AnimatedContainer(
          duration: tokens.focusMove,
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            color: focused
                ? Color.alphaBlend(focus.fill, tokens.restFill)
                : pill && chosen
                ? Color.alphaBlend(tokens.restFillOverArt, tokens.base)
                : Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(tokens.tabFocusRadius),
              side: focused ? focus.outsideRing : BorderSide.none,
            ),
          ),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: label,
                  style: tokens.tabLabel(color, focused: focused, chosen: chosen),
                ),
                if (count != null)
                  TextSpan(
                    text: '  $count',
                    style: tokens.text(13, 18, tokens.textTertiary, weight: FontWeight.w500),
                  ),
              ],
            ),
            maxLines: 1,
          ),
        ),
        const SizedBox(height: 3),
        Padding(
          padding: const EdgeInsets.only(left: 6),
          // One indicator at a time: the underline hides while the tab has the focus ring (12-10).
          child: AnimatedOpacity(
            opacity: chosen && !focused && !pill ? 1 : 0,
            duration: tokens.focusMove,
            child: Container(
              width: 16,
              height: 2,
              decoration: BoxDecoration(color: tokens.accent, borderRadius: BorderRadius.circular(1)),
            ),
          ),
        ),
      ],
    );
  }
}

/// An on-screen keyboard key: the rest fill with an inner line, radius 10; focused, the tint and an outside ring,
/// no scale (keys sit at a 50 dp pitch).
class NgKey extends StatelessWidget {
  const NgKey({super.key, required this.focused, required this.child, this.size = const Size(44, 33)});

  final bool focused;
  final Widget child;
  final Size size;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final focus = tokens.focus;
    return Container(
      width: size.width,
      height: size.height,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: focused ? Color.alphaBlend(focus.fill, tokens.restFill) : tokens.restFill,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.keyRadius),
          side: focused ? focus.outsideRing : BorderSide(color: tokens.innerLine),
        ),
      ),
      child: DefaultTextStyle(
        style: tokens.text(15, 18, focused ? focus.onFill : tokens.textPrimary, weight: FontWeight.w600),
        child: IconTheme(
          data: IconThemeData(color: focused ? focus.iconOnFill : tokens.textPrimary, size: 16),
          child: child,
        ),
      ),
    );
  }
}

/// The page every NG screen sits on: the solid S2 base tone (12-10 decision: no page vignette, because a
/// large gradient over a few 8-bit levels shows as coloured rings on a TV). Painted once for the whole screen,
/// under the rail too, so there is never a strip behind the rail.
class NgWarmVignette extends StatelessWidget {
  const NgWarmVignette({super.key});

  @override
  Widget build(BuildContext context) => ColoredBox(color: NgTokens.of(context).base);
}

/// The 40 dp fade into the page colour along the bottom edge (S3 st-05): whatever scrolls past the bottom dissolves
/// instead of being cut. Eased over many stops and only 40 dp tall, so it cannot show bands.
class NgBottomFade extends StatelessWidget {
  const NgBottomFade({super.key, this.height = 40});

  final double height;

  @override
  Widget build(BuildContext context) {
    final base = NgTokens.of(context).base;
    const steps = 16;
    return IgnorePointer(
      child: SizedBox(
        height: height,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [for (var i = 0; i <= steps; i++) base.withValues(alpha: Curves.easeIn.transform(i / steps))],
              stops: [for (var i = 0; i <= steps; i++) i / steps],
            ),
          ),
        ),
      ),
    );
  }
}

/// A thick-glass sheet without live blur (the Shield fallback): #1C1A18 at .95, a 1 dp inner line, radius 20 and a
/// black shadow.
class NgSheet extends StatelessWidget {
  const NgSheet({super.key, required this.child, this.padding = const EdgeInsets.all(20), this.width});

  final Widget child;
  final EdgeInsets padding;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return Container(
      width: width,
      padding: padding,
      decoration: ShapeDecoration(
        color: tokens.panelSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.panelRadius),
          side: BorderSide(color: tokens.hairline),
        ),
        shadows: const [BoxShadow(color: Color(0x73000000), blurRadius: 60, offset: Offset(0, 24))],
      ),
      child: child,
    );
  }
}

/// The profile in the rail (S2): a muted dark-brown 22 disc with the bold initial, the same for every profile, so the
/// rail stays calm next to the art (Plex's own avatar pictures are bright initial tiles).
class NgProfileDisc extends StatelessWidget {
  const NgProfileDisc({super.key, required this.name, this.size = 22});

  final String name;
  final double size;

  static const Color fill = Color(0xFF5A4638);

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(color: fill, shape: BoxShape.circle),
      child: Text(
        initialOf(name),
        style: tokens.text(size * 12 / 22, size * 14 / 22, tokens.textPrimary, weight: FontWeight.w700),
      ),
    );
  }
}
