import 'package:flutter/widgets.dart';

import '../../../services/bundled_fonts.dart';

/// Visual tokens for the new TV UI. Every colour, size, shape and duration a TV widget uses comes from
/// here, so a design change is a token change (TV-SPEC.md sections 2, 3, 15 and "Shape, surface and focus").
///
/// The look is rounded and soft (Nick, 12-10): pill buttons, cards with 10-12 dp corners, panels with
/// 16-20 dp corners, and focus shown by scale plus a bright fill or a soft glow, never a square outline.
@immutable
class NgTokens {
  const NgTokens({
    required this.base,
    required this.rail,
    required this.placeholder,
    required this.panelSurface,
    required this.textPrimary,
    required this.textBody,
    required this.textSecondary,
    required this.textTertiary,
    required this.textQuaternary,
    required this.accent,
    required this.hairline,
    required this.focusFill,
    required this.focusOnFill,
    required this.restFill,
    required this.currentFill,
    required this.focusGlow,
    required this.focusRing,
    required this.fontFamily,
    required this.railRestWidth,
    required this.railOpenWidth,
    required this.railSheetInset,
    required this.railSheetRadius,
    required this.railMarkSize,
    required this.railIconSize,
    required this.railRowHeight,
    required this.menuPanelWidth,
    required this.contentLeft,
    required this.contentRightInset,
    required this.cardGap,
    required this.posterSize,
    required this.landscapeSize,
    required this.posterRadius,
    required this.landscapeRadius,
    required this.panelRadius,
    required this.chipRadius,
    required this.tagHeight,
    required this.buttonHeight,
    required this.focusRingWidth,
    required this.focusGlowBlur,
    required this.focusScale,
    required this.buttonFocusScale,
    required this.rowFocusScale,
    required this.heroTitleSize,
    required this.heroLogoMaxHeight,
    required this.heroLogoMaxWidth,
    required this.heroHeight,
    required this.focusMove,
    required this.rowScroll,
    required this.pageScroll,
    required this.railToggle,
    required this.railLabelFade,
    required this.dim,
    required this.panel,
    required this.heroCrossfade,
    required this.heroInterval,
    required this.heroIdle,
  });

  /// The values from the design spec.
  static const NgTokens tv = NgTokens(
    base: Color(0xFF121110),
    rail: Color(0xFF0C0B0A),
    placeholder: Color(0xFF1A1917),
    panelSurface: Color(0xFF1E1C1A),
    textPrimary: Color(0xFFF6EFE7),
    textBody: Color(0xFFDED8CF),
    textSecondary: Color(0xFFCFC9C0),
    textTertiary: Color(0xFFA9A39A),
    textQuaternary: Color(0xFF857F76),
    accent: Color(0xFFF2B48E),
    hairline: Color(0x14F6EFE7),
    focusFill: Color(0xFFF6EFE7),
    focusOnFill: Color(0xFF121110),
    restFill: Color(0x1CF6EFE7),
    currentFill: Color(0x1CF6EFE7),
    focusGlow: Color(0x8C000000),
    focusRing: Color(0xFFF6EFE7),
    fontFamily: BundledFonts.uiFontFamily,
    railRestWidth: 64,
    railOpenWidth: 204,
    railSheetInset: 10,
    railSheetRadius: 20,
    railMarkSize: 24,
    railIconSize: 18,
    railRowHeight: 30,
    menuPanelWidth: 260,
    contentLeft: 92,
    contentRightInset: 40,
    cardGap: 12,
    posterSize: Size(88, 132),
    landscapeSize: Size(152, 86),
    posterRadius: 10,
    landscapeRadius: 12,
    panelRadius: 18,
    chipRadius: 5,
    tagHeight: 17,
    buttonHeight: 30,
    focusRingWidth: 2.5,
    focusGlowBlur: 36,
    focusScale: 1.08,
    buttonFocusScale: 1.06,
    rowFocusScale: 1.03,
    heroTitleSize: 46,
    heroLogoMaxHeight: 72,
    heroLogoMaxWidth: 380,
    heroHeight: 240,
    focusMove: Duration(milliseconds: 120),
    rowScroll: Duration(milliseconds: 180),
    pageScroll: Duration(milliseconds: 220),
    railToggle: Duration(milliseconds: 180),
    railLabelFade: Duration(milliseconds: 120),
    dim: Duration(milliseconds: 140),
    panel: Duration(milliseconds: 180),
    heroCrossfade: Duration(milliseconds: 400),
    heroInterval: Duration(seconds: 8),
    heroIdle: Duration(seconds: 3),
  );

  /// The tokens TV widgets paint with.
  static NgTokens of(BuildContext context) => tv;

  /// Page background, the colour art fades into.
  final Color base;
  final Color rail;

  /// Static stand-in for art that has not loaded; never a shimmer.
  final Color placeholder;

  /// Side panels and menus.
  final Color panelSurface;
  final Color textPrimary;
  final Color textBody;
  final Color textSecondary;
  final Color textTertiary;

  /// Rail icons at rest.
  final Color textQuaternary;

  /// Apricot: progress and checks only; focus is shown by brightness, not colour.
  final Color accent;
  final Color hairline;

  /// The bright fill of a focused button or rail row, and the text on it.
  final Color focusFill;
  final Color focusOnFill;

  /// A resting button's tonal fill.
  final Color restFill;

  /// The tonal pill or circle behind the current page in the rail and the current tab.
  final Color currentFill;

  /// The neutral lift shadow under a focused card or pill (no coloured glow).
  final Color focusGlow;

  /// The rounded ring of a focused card.
  final Color focusRing;
  final String fontFamily;

  final double railRestWidth;
  final double railOpenWidth;

  /// The open rail floats as a sheet this far in from the screen edges, with this radius.
  final double railSheetInset;
  final double railSheetRadius;
  final double railMarkSize;
  final double railIconSize;
  final double railRowHeight;
  final double menuPanelWidth;

  /// Left edge of page content beside the rail (rail 64 + gutter 28).
  final double contentLeft;

  /// Safe distance kept from the right edge.
  final double contentRightInset;
  final double cardGap;
  final Size posterSize;
  final Size landscapeSize;
  final double posterRadius;
  final double landscapeRadius;
  final double panelRadius;

  /// Format tags.
  final double chipRadius;
  final double tagHeight;
  final double buttonHeight;
  final double focusRingWidth;
  final double focusGlowBlur;
  final double focusScale;
  final double buttonFocusScale;

  /// List rows in panels and the rail.
  final double rowFocusScale;

  /// The spotlight title in text, when there is no logo art.
  final double heroTitleSize;
  final double heroLogoMaxHeight;
  final double heroLogoMaxWidth;

  /// Where the spotlight ends and the first row begins.
  final double heroHeight;

  final Duration focusMove;
  final Duration rowScroll;
  final Duration pageScroll;
  final Duration railToggle;
  final Duration railLabelFade;
  final Duration dim;
  final Duration panel;
  final Duration heroCrossfade;
  final Duration heroInterval;
  final Duration heroIdle;

  /// The UI family at [size] / [height] in [color], the one family the TV UI uses.
  TextStyle text(double size, double height, Color color, {FontWeight weight = FontWeight.w400}) => TextStyle(
    fontFamily: fontFamily,
    fontSize: size,
    height: height / size,
    color: color,
    fontWeight: weight,
    letterSpacing: 0,
  );

  /// Row titles (Title 15/20 600).
  TextStyle get rowTitle => text(15, 20, textPrimary, weight: FontWeight.w600);

  /// Synopsis and panel rows (Body 13/19).
  TextStyle get body => text(13, 19, textBody);

  /// The metadata line and the clock (Meta 12/16 500).
  TextStyle get meta => text(12, 16, textSecondary, weight: FontWeight.w500);

  /// Card captions (Caption 11.5/15).
  TextStyle get caption => text(11.5, 15, textTertiary);

  /// Display 46/48 800: the spotlight title when there is no logo.
  TextStyle get display => text(heroTitleSize, heroTitleSize + 2, textPrimary, weight: FontWeight.w800);

  /// The lift under a focused card or pill.
  List<BoxShadow> get lift => [BoxShadow(color: focusGlow, blurRadius: focusGlowBlur, offset: const Offset(0, 18))];
}
