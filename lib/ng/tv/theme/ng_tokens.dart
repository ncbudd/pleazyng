import 'package:flutter/widgets.dart';

import '../../../services/bundled_fonts.dart';

/// How focus is drawn, as one swappable set (CRITIQUE-1 Synthesis S1, 5.2). The default is "Ember edge":
/// an apricot ring around the shape on a warm tinted fill, light text, a small scale-up and a black lift.
/// Nick may still pick a filled focus instead; [apricotFill] and [creamFill] are those choices.
@immutable
class NgFocusStyle {
  const NgFocusStyle({
    required this.fill,
    required this.onFill,
    required this.iconOnFill,
    required this.ring,
    required this.ringWidth,
    required this.cardRingWidth,
    required this.buttonScale,
    required this.rowScale,
    required this.cardScale,
    required this.liftColor,
    required this.liftBlur,
    required this.liftOffset,
    required this.cardLiftColor,
    required this.cardLiftBlur,
    required this.cardLiftOffset,
  });

  /// Ember edge: ring #F2B48E, fill rgba(242,180,142,.26), text #F6EFE7, icons apricot.
  static const NgFocusStyle emberEdge = NgFocusStyle(
    fill: Color(0x42F2B48E),
    onFill: Color(0xFFF6EFE7),
    iconOnFill: Color(0xFFF2B48E),
    ring: Color(0xFFF2B48E),
    ringWidth: 2.5,
    cardRingWidth: 3,
    buttonScale: 1.05,
    rowScale: 1.02,
    cardScale: 1.06,
    liftColor: Color(0x80000000),
    liftBlur: 24,
    liftOffset: 10,
    cardLiftColor: Color(0x99000000),
    cardLiftBlur: 32,
    cardLiftOffset: 16,
  );

  /// The filled alternative: apricot fill, dark ink, no ring on controls (cards keep the ring).
  static const NgFocusStyle apricotFill = NgFocusStyle(
    fill: Color(0xFFF2B48E),
    onFill: Color(0xFF1A1411),
    iconOnFill: Color(0xFF1A1411),
    ring: Color(0xFFF2B48E),
    ringWidth: 0,
    cardRingWidth: 3,
    buttonScale: 1.05,
    rowScale: 1.02,
    cardScale: 1.06,
    liftColor: Color(0x80000000),
    liftBlur: 24,
    liftOffset: 10,
    cardLiftColor: Color(0x99000000),
    cardLiftBlur: 32,
    cardLiftOffset: 16,
  );

  /// The research default (Compose for TV / tvOS): cream fill, dark ink, a cream ring on cards.
  static const NgFocusStyle creamFill = NgFocusStyle(
    fill: Color(0xFFF6EFE7),
    onFill: Color(0xFF121110),
    iconOnFill: Color(0xFF121110),
    ring: Color(0xFFF6EFE7),
    ringWidth: 0,
    cardRingWidth: 2.5,
    buttonScale: 1.06,
    rowScale: 1.03,
    cardScale: 1.08,
    liftColor: Color(0x8C000000),
    liftBlur: 30,
    liftOffset: 14,
    cardLiftColor: Color(0x8C000000),
    cardLiftBlur: 36,
    cardLiftOffset: 18,
  );

  /// The tint under a focused control or row.
  final Color fill;

  /// Text on [fill]; icons use [iconOnFill].
  final Color onFill;
  final Color iconOnFill;

  /// The hard ring that follows the shape's radius (0 = none on controls).
  final Color ring;
  final double ringWidth;
  final double cardRingWidth;
  final double buttonScale;
  final double rowScale;
  final double cardScale;
  final Color liftColor;
  final double liftBlur;
  final double liftOffset;
  final Color cardLiftColor;
  final double cardLiftBlur;
  final double cardLiftOffset;

  /// The black lift under a focused control (no coloured glow).
  List<BoxShadow> get lift => [BoxShadow(color: liftColor, blurRadius: liftBlur, offset: Offset(0, liftOffset))];

  /// The black lift under a focused card.
  List<BoxShadow> get cardLift => [
    BoxShadow(color: cardLiftColor, blurRadius: cardLiftBlur, offset: Offset(0, cardLiftOffset)),
  ];

  /// The ring as a border side, or none.
  BorderSide get ringSide => ringWidth <= 0 ? BorderSide.none : BorderSide(color: ring, width: ringWidth);
}

/// Visual tokens for the new TV UI. Every colour, size, shape and duration a TV widget uses comes from here, so a
/// design change is a token change (TV-SPEC.md; CRITIQUE-1 Synthesis S1 for type, focus, shape and motion).
///
/// Shape carries meaning: pills are only for action buttons; rows and cards are rounded rectangles; panels are
/// 18-20 dp sheets. Focus is drawn from [focus], one swappable set.
@immutable
class NgTokens {
  const NgTokens({
    required this.base,
    required this.placeholder,
    required this.panelSurface,
    required this.textPrimary,
    required this.textBody,
    required this.textSecondary,
    required this.textTertiary,
    required this.textQuaternary,
    required this.accent,
    required this.hairline,
    required this.restFill,
    required this.currentFill,
    required this.railDim,
    required this.focus,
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
    required this.rowRadius,
    required this.panelRadius,
    required this.chipRadius,
    required this.tagHeight,
    required this.buttonHeight,
    required this.heroTitleSize,
    required this.heroLogoMaxHeight,
    required this.heroLogoMaxWidth,
    required this.useTitleLogos,
    required this.posterQualityLine,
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

  /// The values in use now.
  static const NgTokens tv = NgTokens(
    base: Color(0xFF121110),
    placeholder: Color(0xFF1A1917),
    panelSurface: Color(0xF21C1A18),
    textPrimary: Color(0xFFF6EFE7),
    textBody: Color(0xFFDED8CF),
    textSecondary: Color(0xFFCFC9C0),
    textTertiary: Color(0xFFA9A39A),
    textQuaternary: Color(0xFFA9A39A),
    accent: Color(0xFFF2B48E),
    hairline: Color(0x1AF6EFE7),
    restFill: Color(0x1AF6EFE7),
    currentFill: Color(0x1FF6EFE7),
    railDim: Color(0x61000000),
    focus: NgFocusStyle.emberEdge,
    fontFamily: BundledFonts.uiFontFamily,
    railRestWidth: 64,
    railOpenWidth: 208,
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
    rowRadius: 12,
    panelRadius: 20,
    chipRadius: 5,
    tagHeight: 17,
    buttonHeight: 36,
    heroTitleSize: 46,
    heroLogoMaxHeight: 64,
    heroLogoMaxWidth: 340,
    useTitleLogos: true,
    posterQualityLine: false,
    heroHeight: 240,
    focusMove: Duration(milliseconds: 150),
    rowScroll: Duration(milliseconds: 200),
    pageScroll: Duration(milliseconds: 300),
    railToggle: Duration(milliseconds: 250),
    railLabelFade: Duration(milliseconds: 150),
    dim: Duration(milliseconds: 200),
    panel: Duration(milliseconds: 250),
    heroCrossfade: Duration(milliseconds: 400),
    heroInterval: Duration(seconds: 8),
    heroIdle: Duration(seconds: 3),
  );

  /// The tokens TV widgets paint with.
  static NgTokens of(BuildContext context) => tv;

  /// Page background, the colour art fades into.
  final Color base;

  /// Static stand-in for art that has not loaded; never a shimmer.
  final Color placeholder;

  /// Sheets and menus (thick glass without the blur for now).
  final Color panelSurface;
  final Color textPrimary;
  final Color textBody;
  final Color textSecondary;
  final Color textTertiary;

  /// Rail icons at rest.
  final Color textQuaternary;

  /// Apricot: the focus ring and tint, progress, checks. Nothing else.
  final Color accent;
  final Color hairline;

  /// A resting action button's translucent fill.
  final Color restFill;

  /// The tonal fill behind the current page in the rail.
  final Color currentFill;

  /// Laid over the page while the rail sheet is open.
  final Color railDim;

  /// How focus is drawn; swap the whole set to try another treatment.
  final NgFocusStyle focus;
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

  /// List rows in the rail and panels: rounded rectangles, not pills.
  final double rowRadius;
  final double panelRadius;

  /// Format tags.
  final double chipRadius;
  final double tagHeight;

  /// Action pills.
  final double buttonHeight;

  /// The spotlight title in text, when there is no logo art (never both).
  final double heroTitleSize;
  final double heroLogoMaxHeight;
  final double heroLogoMaxWidth;

  /// Title logos on or off (a setting later: Appearance > Title logos).
  final bool useTitleLogos;

  /// "1080p is silent, everything else is named": a 4K / 3D line under every poster (Nick to choose).
  final bool posterQualityLine;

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

  /// The UI family at [size] / [height] in [color].
  TextStyle text(double size, double height, Color color, {FontWeight weight = FontWeight.w400}) => TextStyle(
    fontFamily: fontFamily,
    fontSize: size,
    height: height / size,
    color: color,
    fontWeight: weight,
    letterSpacing: 0,
  );

  /// Title text 46/48 700: the spotlight title when there is no logo.
  TextStyle get display => text(heroTitleSize, heroTitleSize + 2, textPrimary, weight: FontWeight.w700);

  /// Row titles 16/20 600.
  TextStyle get rowTitle => text(16, 20, textPrimary, weight: FontWeight.w600);

  /// Synopsis and descriptions, body 14/20.
  TextStyle get body => text(14, 20, textBody);

  /// The metadata line and the clock, meta 13/18 500.
  TextStyle get meta => text(13, 18, textSecondary, weight: FontWeight.w500);

  /// Card captions 12/16 500.
  TextStyle get caption => text(12, 16, textSecondary, weight: FontWeight.w500);

  /// Card caption title line 13/600.
  TextStyle captionTitle(Color color) => text(13, 16, color, weight: FontWeight.w600);

  /// Button labels 14/18, 600 resting and 700 focused.
  TextStyle buttonLabel(Color color, {required bool focused}) =>
      text(14, 18, color, weight: focused ? FontWeight.w700 : FontWeight.w600);

  /// Format tags 11, 700.
  TextStyle tag(Color color) => text(11, 13, color, weight: FontWeight.w700);
}
