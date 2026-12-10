import 'package:flutter/material.dart';

import '../../../widgets/app_icon.dart';
import '../theme/ng_tokens.dart';

/// Small presentational pieces of the TV UI. Logic never paints; it hands these a state (focused, current)
/// and they draw it from [NgTokens], so the visual design can change here without touching behaviour.

/// A pill button: resting on a soft fill, focused with the bright fill and a small scale.
class NgPillButton extends StatelessWidget {
  const NgPillButton({super.key, required this.label, required this.focused, this.icon});

  final String label;
  final bool focused;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final foreground = focused ? tokens.focusOnFill : tokens.textPrimary;
    return AnimatedScale(
      scale: focused ? tokens.buttonFocusScale : 1,
      duration: tokens.focusMove,
      curve: Curves.easeOut,
      child: AnimatedContainer(
        duration: tokens.focusMove,
        height: tokens.buttonHeight,
        padding: EdgeInsets.symmetric(horizontal: icon == null ? 18 : 14),
        decoration: ShapeDecoration(
          color: focused ? tokens.focusFill : tokens.restFill,
          shape: const StadiumBorder(),
          shadows: focused ? tokens.lift : const [],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[AppIcon(icon, size: 16, color: foreground, fill: 1), const SizedBox(width: 6)],
            Text(label, style: tokens.text(13, 16, foreground, weight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

/// The frame of a card: rounded art that scales up on focus with a ring that follows the radius and a lift.
class NgCardFrame extends StatelessWidget {
  const NgCardFrame({super.key, required this.size, required this.radius, required this.focused, required this.child});

  final Size size;
  final double radius;
  final bool focused;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));
    return AnimatedScale(
      scale: focused ? tokens.focusScale : 1,
      duration: tokens.focusMove,
      curve: Curves.easeOut,
      child: AnimatedContainer(
        duration: tokens.focusMove,
        width: size.width,
        height: size.height,
        decoration: ShapeDecoration(color: tokens.placeholder, shape: shape, shadows: focused ? tokens.lift : const []),
        foregroundDecoration: focused
            ? ShapeDecoration(
                shape: shape.copyWith(
                  side: BorderSide(color: tokens.focusRing, width: tokens.focusRingWidth),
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
      child: Text(label, style: tokens.text(10.5, 12, tokens.textPrimary, weight: FontWeight.w700)),
    );
  }
}

/// One row of a rail or a panel: an icon and a label; the bright fill and a small scale when focused, a tonal
/// pill when it is the current page.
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
    final foreground = focused
        ? tokens.focusOnFill
        : current
        ? tokens.textPrimary
        : tokens.textTertiary;
    return AnimatedScale(
      scale: focused ? tokens.rowFocusScale : 1,
      duration: tokens.focusMove,
      curve: Curves.easeOut,
      child: AnimatedContainer(
        duration: tokens.focusMove,
        height: height,
        decoration: ShapeDecoration(
          color: focused
              ? tokens.focusFill
              : current
              ? tokens.currentFill
              : Colors.transparent,
          shape: const StadiumBorder(),
          shadows: focused ? tokens.lift : const [],
        ),
        padding: const EdgeInsets.symmetric(horizontal: 11),
        child: Row(
          children: [
            SizedBox(
              width: 20,
              child: Center(child: leading ?? (icon == null ? null : AppIcon(icon, size: 18, color: foreground))),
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
                    13,
                    16,
                    foreground,
                    weight: focused || current ? FontWeight.w600 : FontWeight.w400,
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
