import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../../../services/bundled_fonts.dart';

/// Visual tokens for the new TV UI. Every colour, size and duration a TV widget uses comes from here, so a
/// design change is a token change. Values follow the design spec (TV-SPEC.md, sections 2, 3, 3.5 and 15);
/// nothing reads them yet.
@immutable
class NgTokens extends ThemeExtension<NgTokens> {
  const NgTokens({
    required this.base,
    required this.rail,
    required this.placeholder,
    required this.textPrimary,
    required this.textBody,
    required this.textSecondary,
    required this.textTertiary,
    required this.focus,
    required this.focusFill,
    required this.rowFocusFill,
    required this.buttonFill,
    required this.fontFamily,
    required this.unit,
    required this.railRestWidth,
    required this.railOpenWidth,
    required this.cardGap,
    required this.posterRadius,
    required this.landscapeRadius,
    required this.focusRingWidth,
    required this.focusScale,
    required this.focusMove,
    required this.rowScroll,
    required this.railToggle,
    required this.panel,
  });

  /// The values from the design spec.
  static const NgTokens tv = NgTokens(
    base: Color(0xFF121110),
    rail: Color(0xFF0C0B0A),
    placeholder: Color(0xFF1A1917),
    textPrimary: Color(0xFFF6EFE7),
    textBody: Color(0xFFDED8CF),
    textSecondary: Color(0xFFCFC9C0),
    textTertiary: Color(0xFFA9A39A),
    focus: Color(0xFFF2B48E),
    focusFill: Color(0xFF3A3631),
    rowFocusFill: Color(0xFF2E2B27),
    buttonFill: Color(0xFF24221F),
    fontFamily: BundledFonts.uiFontFamily,
    unit: 4,
    railRestWidth: 64,
    railOpenWidth: 208,
    cardGap: 12,
    posterRadius: 5,
    landscapeRadius: 6,
    focusRingWidth: 2,
    focusScale: 1.05,
    focusMove: Duration(milliseconds: 120),
    rowScroll: Duration(milliseconds: 180),
    railToggle: Duration(milliseconds: 160),
    panel: Duration(milliseconds: 180),
  );

  /// The tokens of the nearest theme, or [tv] when the theme has none.
  static NgTokens of(BuildContext context) => Theme.of(context).extension<NgTokens>() ?? tv;

  final Color base;
  final Color rail;
  final Color placeholder;
  final Color textPrimary;
  final Color textBody;
  final Color textSecondary;
  final Color textTertiary;

  /// The one focus colour (apricot); nothing glows.
  final Color focus;
  final Color focusFill;
  final Color rowFocusFill;
  final Color buttonFill;
  final String fontFamily;

  /// Base spacing unit; every gap is a multiple of it.
  final double unit;
  final double railRestWidth;
  final double railOpenWidth;
  final double cardGap;
  final double posterRadius;
  final double landscapeRadius;
  final double focusRingWidth;
  final double focusScale;
  final Duration focusMove;
  final Duration rowScroll;
  final Duration railToggle;
  final Duration panel;

  @override
  NgTokens copyWith({
    Color? base,
    Color? rail,
    Color? placeholder,
    Color? textPrimary,
    Color? textBody,
    Color? textSecondary,
    Color? textTertiary,
    Color? focus,
    Color? focusFill,
    Color? rowFocusFill,
    Color? buttonFill,
    String? fontFamily,
    double? unit,
    double? railRestWidth,
    double? railOpenWidth,
    double? cardGap,
    double? posterRadius,
    double? landscapeRadius,
    double? focusRingWidth,
    double? focusScale,
    Duration? focusMove,
    Duration? rowScroll,
    Duration? railToggle,
    Duration? panel,
  }) {
    return NgTokens(
      base: base ?? this.base,
      rail: rail ?? this.rail,
      placeholder: placeholder ?? this.placeholder,
      textPrimary: textPrimary ?? this.textPrimary,
      textBody: textBody ?? this.textBody,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      focus: focus ?? this.focus,
      focusFill: focusFill ?? this.focusFill,
      rowFocusFill: rowFocusFill ?? this.rowFocusFill,
      buttonFill: buttonFill ?? this.buttonFill,
      fontFamily: fontFamily ?? this.fontFamily,
      unit: unit ?? this.unit,
      railRestWidth: railRestWidth ?? this.railRestWidth,
      railOpenWidth: railOpenWidth ?? this.railOpenWidth,
      cardGap: cardGap ?? this.cardGap,
      posterRadius: posterRadius ?? this.posterRadius,
      landscapeRadius: landscapeRadius ?? this.landscapeRadius,
      focusRingWidth: focusRingWidth ?? this.focusRingWidth,
      focusScale: focusScale ?? this.focusScale,
      focusMove: focusMove ?? this.focusMove,
      rowScroll: rowScroll ?? this.rowScroll,
      railToggle: railToggle ?? this.railToggle,
      panel: panel ?? this.panel,
    );
  }

  @override
  NgTokens lerp(covariant NgTokens? other, double t) {
    if (other == null) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    double d(double a, double b) => lerpDouble(a, b, t)!;
    final pick = t < 0.5 ? this : other;
    return NgTokens(
      base: c(base, other.base),
      rail: c(rail, other.rail),
      placeholder: c(placeholder, other.placeholder),
      textPrimary: c(textPrimary, other.textPrimary),
      textBody: c(textBody, other.textBody),
      textSecondary: c(textSecondary, other.textSecondary),
      textTertiary: c(textTertiary, other.textTertiary),
      focus: c(focus, other.focus),
      focusFill: c(focusFill, other.focusFill),
      rowFocusFill: c(rowFocusFill, other.rowFocusFill),
      buttonFill: c(buttonFill, other.buttonFill),
      fontFamily: pick.fontFamily,
      unit: d(unit, other.unit),
      railRestWidth: d(railRestWidth, other.railRestWidth),
      railOpenWidth: d(railOpenWidth, other.railOpenWidth),
      cardGap: d(cardGap, other.cardGap),
      posterRadius: d(posterRadius, other.posterRadius),
      landscapeRadius: d(landscapeRadius, other.landscapeRadius),
      focusRingWidth: d(focusRingWidth, other.focusRingWidth),
      focusScale: d(focusScale, other.focusScale),
      focusMove: pick.focusMove,
      rowScroll: pick.rowScroll,
      railToggle: pick.railToggle,
      panel: pick.panel,
    );
  }
}
