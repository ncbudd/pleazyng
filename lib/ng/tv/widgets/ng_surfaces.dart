import 'package:flutter/material.dart';

import '../../../widgets/app_icon.dart';
import '../theme/ng_tokens.dart';

/// Small presentational pieces of the TV UI. Logic never paints; it hands these a state (focused, current)
/// and they draw it from [NgTokens] (focus from [NgTokens.focus]), so the visual design can change here
/// without touching behaviour.

/// An action pill (Play, Details): a translucent fill at rest; focused, the focus set's tint, ring, scale and
/// lift.
class NgPillButton extends StatelessWidget {
  const NgPillButton({super.key, required this.label, required this.focused, this.icon});

  final String label;
  final bool focused;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final focus = tokens.focus;
    final foreground = focused ? focus.onFill : tokens.textPrimary;
    return AnimatedScale(
      scale: focused ? focus.buttonScale : 1,
      duration: tokens.focusMove,
      curve: Curves.easeOutCubic,
      child: Container(
        height: tokens.buttonHeight,
        padding: EdgeInsets.symmetric(horizontal: icon == null ? 18 : 16),
        decoration: ShapeDecoration(
          color: focused ? Color.alphaBlend(focus.fill, tokens.base) : tokens.restFill,
          shape: StadiumBorder(side: focused ? focus.ringSide : BorderSide(color: tokens.hairline)),
          shadows: focused ? focus.lift : const [],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              AppIcon(icon, size: 16, color: focused ? focus.iconOnFill : foreground, fill: 1),
              const SizedBox(width: 6),
            ],
            Text(label, style: tokens.buttonLabel(foreground, focused: focused)),
          ],
        ),
      ),
    );
  }
}

/// The frame of a card: rounded art; focused, a hard ring that follows the radius, a small scale and a black lift.
class NgCardFrame extends StatelessWidget {
  const NgCardFrame({super.key, required this.size, required this.radius, required this.focused, required this.child});

  final Size size;
  final double radius;
  final bool focused;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final focus = tokens.focus;
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));
    return AnimatedScale(
      scale: focused ? focus.cardScale : 1,
      duration: tokens.focusMove,
      curve: Curves.easeOutCubic,
      child: Container(
        width: size.width,
        height: size.height,
        decoration: ShapeDecoration(
          color: tokens.placeholder,
          shape: shape,
          shadows: focused ? focus.cardLift : const [],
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
          child: child,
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
          height: 3,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: tokens.textPrimary.withValues(alpha: 0.25)),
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

/// An outlined format tag ([4K] [Dolby Vision] [Atmos]).
class NgFormatTag extends StatelessWidget {
  const NgFormatTag({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return Container(
      height: tokens.tagHeight,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.chipRadius),
          side: BorderSide(color: tokens.textPrimary.withValues(alpha: 0.28)),
        ),
      ),
      child: Text(label, style: tokens.tag(tokens.textPrimary)),
    );
  }
}

/// One row of the rail or a panel: a rounded rectangle with an icon and a label; focused, the focus set's tint,
/// ring and a small scale; the current page gets a tonal fill.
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
    this.height = 34,
  });

  final bool focused;
  final bool current;
  final String label;
  final IconData? icon;
  final Widget? leading;
  final Widget? trailing;
  final bool showLabel;
  final double height;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final focus = tokens.focus;
    final foreground = focused
        ? focus.onFill
        : current
        ? tokens.textPrimary
        : tokens.textBody;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(tokens.rowRadius),
      side: focused ? focus.ringSide : BorderSide.none,
    );
    return AnimatedScale(
      scale: focused ? focus.rowScale : 1,
      duration: tokens.focusMove,
      curve: Curves.easeOutCubic,
      child: Container(
        height: height,
        decoration: ShapeDecoration(
          color: focused
              ? Color.alphaBlend(focus.fill, tokens.panelSurface)
              : current
              ? tokens.currentFill
              : Colors.transparent,
          shape: shape,
          shadows: focused ? focus.lift : const [],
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
              Expanded(
                child: Text(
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
            if (showLabel && trailing != null) trailing!,
          ],
        ),
      ),
    );
  }
}
