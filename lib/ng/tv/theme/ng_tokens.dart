// ignore_for_file: prefer_initializing_formals
import 'package:flutter/material.dart';
import '../../../theme/mono_tokens.dart';
import '../../../theme/mono_theme.dart';

import '../../../services/bundled_fonts.dart';
import '../../core/prefs/ng_prefs.dart';
import 'ng_obsidian.dart';
import 'ng_perf.dart';

/// How focus is drawn, as one swappable set (S2-SPEC §2 "Focus"). The default is "Ember edge": an apricot ring
/// around the shape on a warm tinted fill, light text, a small scale-up and a black lift. Cards carry the S2
/// fallback: a thicker ring with a dark keyline just inside it, and the other cards of the focused row dimmed.
/// Ember edge is final (Nick 12-10); [apricotFill] and [creamFill] stay in code as the alternatives.
@immutable
class NgFocusStyle {
  const NgFocusStyle({
    required this.fill,
    required this.onFill,
    required this.iconOnFill,
    required this.ring,
    required this.ringWidth,
    required this.cardRingWidth,
    required this.cardKeyline,
    required this.cardKeylineWidth,
    required this.rowMateBrightness,
    required this.buttonScale,
    required this.rowScale,
    required this.cardScale,
    required this.landscapeCardScale,
    required this.liftColor,
    required this.liftBlur,
    required this.liftOffset,
    required this.cardLiftColor,
    required this.cardLiftBlur,
    required this.cardLiftOffset,
    this.cardGap = 0,
    this.restBrightness = 1,
    this.sheen = false,
  });

  /// Obsidian (S4, the default): a 2 dp white 92% ring on every focused card with a 3 dp canvas-coloured gap
  /// between it and the art, a diagonal glass sheen, scale 1.06, and unfocused cards at 86% brightness. Controls
  /// take a white tint and a white ring; the accent glow comes from the art ([NgAccent]), not from this set.
  static const NgFocusStyle obsidian = NgFocusStyle(
    fill: Color(0x24F5F7FA),
    onFill: NgObsidian.platinumBright,
    iconOnFill: NgObsidian.platinumBright,
    ring: Color(0xF2F5F7FA),
    ringWidth: 2,
    cardRingWidth: NgObsidian.focusRingWidth,
    cardKeyline: NgObsidian.canvas,
    cardKeylineWidth: 0,
    rowMateBrightness: NgObsidian.restBrightness,
    buttonScale: 1.03,
    rowScale: 1,
    cardScale: NgObsidian.focusScale,
    landscapeCardScale: NgObsidian.focusScale,
    liftColor: Color(0x80000000),
    liftBlur: 24,
    liftOffset: 10,
    cardLiftColor: Color(0xE6000000),
    cardLiftBlur: 30,
    cardLiftOffset: 12,
    cardGap: NgObsidian.focusRingGap,
    restBrightness: NgObsidian.restBrightness,
    sheen: false,
  );

  /// Ember edge (S2): ring #F2B48E, tint rgba(242,180,142,.26), text #F6EFE7, icons apricot; cards ring 4 with a
  /// 1.5 dp #121110 keyline, row-mates at 68%.
  static const NgFocusStyle emberEdge = NgFocusStyle(
    fill: Color(0x42F2B48E),
    onFill: Color(0xFFF6EFE7),
    iconOnFill: Color(0xFFF2B48E),
    ring: Color(0xFFF2B48E),
    ringWidth: 2.5,
    cardRingWidth: 4,
    cardKeyline: Color(0xFF121110),
    cardKeylineWidth: 1.5,
    rowMateBrightness: 1,
    buttonScale: 1.03,
    rowScale: 1,
    cardScale: 1.05,
    landscapeCardScale: 1.04,
    liftColor: Color(0x80000000),
    liftBlur: 24,
    liftOffset: 10,
    cardLiftColor: Color(0x99000000),
    cardLiftBlur: 32,
    cardLiftOffset: 16,
  );

  /// The filled alternative: apricot fill, dark ink, no ring on controls (cards keep the ring and keyline).
  static const NgFocusStyle apricotFill = NgFocusStyle(
    fill: Color(0xFFF2B48E),
    onFill: Color(0xFF1A1411),
    iconOnFill: Color(0xFF1A1411),
    ring: Color(0xFFF2B48E),
    ringWidth: 0,
    cardRingWidth: 4,
    cardKeyline: Color(0xFF121110),
    cardKeylineWidth: 1.5,
    rowMateBrightness: 1,
    buttonScale: 1.03,
    rowScale: 1,
    cardScale: 1.05,
    landscapeCardScale: 1.04,
    liftColor: Color(0x80000000),
    liftBlur: 24,
    liftOffset: 10,
    cardLiftColor: Color(0x99000000),
    cardLiftBlur: 32,
    cardLiftOffset: 16,
  );

  /// The research default (Compose for TV / tvOS): cream fill, dark ink, a cream ring on cards, nothing dimmed.
  static const NgFocusStyle creamFill = NgFocusStyle(
    fill: Color(0xFFF6EFE7),
    onFill: Color(0xFF121110),
    iconOnFill: Color(0xFF121110),
    ring: Color(0xFFF6EFE7),
    ringWidth: 0,
    cardRingWidth: 3,
    cardKeyline: Color(0xFF121110),
    cardKeylineWidth: 0,
    rowMateBrightness: 1,
    buttonScale: 1.06,
    rowScale: 1,
    cardScale: 1.08,
    landscapeCardScale: 1.04,
    liftColor: Color(0x8C000000),
    liftBlur: 30,
    liftOffset: 14,
    cardLiftColor: Color(0x8C000000),
    cardLiftBlur: 36,
    cardLiftOffset: 18,
  );

  /// The tint over the rest fill of a focused control or row.
  final Color fill;

  /// Text on [fill]; icons use [iconOnFill].
  final Color onFill;
  final Color iconOnFill;

  /// The hard ring that follows the shape's radius (0 = none on controls).
  final Color ring;
  final double ringWidth;
  final double cardRingWidth;

  /// The dark line just inside a focused card's ring, over the art's edge (0 = none).
  final Color cardKeyline;
  final double cardKeylineWidth;

  /// Brightness of the other cards in the focused row (1 = no dimming).
  final double rowMateBrightness;
  final double buttonScale;

  /// List rows do not scale (S2: rows scale 1.00).
  final double rowScale;
  final double cardScale;

  /// Landscape cards scale less so the ring keeps 4.5 dp from the neighbour (S2 choice 2).
  final double landscapeCardScale;
  final Color liftColor;
  final double liftBlur;
  final double liftOffset;
  final Color cardLiftColor;
  final double cardLiftBlur;
  final double cardLiftOffset;

  /// The canvas-coloured gap between a focused card's art and its ring (0 = the ring touches the art).
  final double cardGap;

  /// Brightness of every unfocused card (1 = untouched); [rowMateBrightness] is the older "row-mates only" form.
  final double restBrightness;

  /// Whether a focused card gets the diagonal glass sheen.
  final bool sheen;

  /// No shadow under a focused control: the Ember ring and tint are the whole focus (Nick 12-10: the dark halo
  /// read as a brown smudge on a TV).
  List<BoxShadow> get lift => const [];

  /// The dark drop under a focused card (Obsidian only: the Ember sets drew none).
  List<BoxShadow> get cardLift => cardGap > 0
      ? [
          BoxShadow(
            color: cardLiftColor,
            blurRadius: NgPerf.blur(cardLiftBlur),
            offset: Offset(0, cardLiftOffset),
            spreadRadius: -8,
          ),
        ]
      : const [];

  /// The soft glow around a focused card, in the art's [accent] (S4 underglow: 0 0 36 -4 at .48, plus a faint white
  /// core), a few wide gaussians at low alpha so the falloff has no visible steps. The Ember sets keep [cardGlow].
  List<BoxShadow> cardGlowFor(Color accent) => cardGap > 0
      ? [
          BoxShadow(color: accent.withValues(alpha: 0.62), blurRadius: NgPerf.blur(38), spreadRadius: -2),
          if (!NgPerf.reduced) BoxShadow(color: accent.withValues(alpha: 0.24), blurRadius: 64, spreadRadius: -2),
          const BoxShadow(color: Color(0x38FFFFFF), blurRadius: 10, spreadRadius: -2),
        ]
      : cardGlow;

  /// The old warm glow of the Ember sets (Nick 12-11).
  List<BoxShadow> get cardGlow => const [
    BoxShadow(color: Color(0x1FF2B48E), blurRadius: 24),
    BoxShadow(color: Color(0x17F2B48E), blurRadius: 48),
    BoxShadow(color: Color(0x0FF2B48E), blurRadius: 80),
  ];

  /// The ring as a border side drawn inside the shape (list rows), or none.
  BorderSide get ringSide => ringWidth <= 0 ? BorderSide.none : BorderSide(color: ring, width: ringWidth);

  /// The ring drawn just outside a shape (pills, tiles, tabs, keys).
  BorderSide get outsideRing => ringWidth <= 0
      ? BorderSide.none
      : BorderSide(color: ring, width: ringWidth, strokeAlign: BorderSide.strokeAlignOutside);

  /// The same style with a thicker ring ("Stronger focus outline").
  NgFocusStyle stronger() => _adjust(strong: true);

  NgFocusStyle _adjust({MonoTokens? palette, bool strong = false}) => NgFocusStyle(
    fill: palette?.accent.withValues(alpha: 0.19) ?? fill,
    onFill: palette?.text ?? onFill,
    iconOnFill: palette?.accent ?? iconOnFill,
    ring: palette?.accent ?? ring,
    ringWidth: strong && ringWidth > 0 ? ringWidth + 2 : ringWidth,
    cardRingWidth: strong ? cardRingWidth + 2 : cardRingWidth,
    cardKeyline: palette?.bg ?? cardKeyline,
    cardKeylineWidth: cardKeylineWidth,
    rowMateBrightness: rowMateBrightness,
    buttonScale: buttonScale,
    rowScale: rowScale,
    cardScale: cardScale,
    landscapeCardScale: landscapeCardScale,
    liftColor: liftColor,
    liftBlur: liftBlur,
    liftOffset: liftOffset,
    cardLiftColor: cardLiftColor,
    cardLiftBlur: cardLiftBlur,
    cardLiftOffset: cardLiftOffset,
    cardGap: cardGap,
    restBrightness: restBrightness,
    sheen: sheen,
  );
}

/// Where a poster's quality ("4K", "3D", "720p") shows at rest (S2 "Poster badges"). "1080p is silent" in every
/// mode. Nick picked (b) [badgeEach] at bottom-right on 12-10 (final, the default); (a) and (c) stay as options.
enum NgPosterQualityMode {
  /// (c) A text line under the poster (S2 card captions); focused: the quality line, then "Title · year".
  line,

  /// (a) One badge for the best copy only ("4K", or "3D" when 3D is the only special copy); focused: the full
  /// quality line, then the title.
  badgeBest,

  /// (b) A badge per special copy, stacked bottom-right 5 in (4K above 3D); focused: "Title · year" only.
  badgeEach,

  /// Nothing until focused.
  off,
}

/// Visual tokens for the new TV UI. Every colour, size, shape and duration a TV widget uses comes from here, so a
/// design change is a token change (S2-SPEC.md §2, which replaces the v1 TV-SPEC look; TV-SPEC still rules where
/// S2 is silent).
///
/// Shape carries meaning: pills are only for action buttons; rows, cards and tiles are rounded rectangles; sheets
/// are 20 dp. Focus is drawn from [focus], one swappable set. The flags hold Nick's open choices (card P102) on
/// their recommended defaults.
@immutable
class NgTokens {
  const NgTokens({
    this.light = false,
    required this.base,
    required this.placeholder,
    required Color panelSurface,
    required this.keyboardSurface,
    required this.textPrimary,
    required this.textBody,
    required this.textSecondary,
    required this.textTertiary,
    required this.textQuaternary,
    required this.accent,
    required this.accentInk,
    required this.watched,
    required this.hairline,
    required this.innerLine,
    required this.restFill,
    required this.restFillOverArt,
    required this.currentFill,
    required this.chosenFill,
    required this.underlay,
    required this.railDim,
    required this.sheetDim,
    required this.vignetteCentre,
    required this.vignetteMid,
    required this.vignetteEdge,
    required NgFocusStyle focus,
    this.fontFamily = BundledFonts.uiFontFamily,
    this.railRestWidth = 96,
    this.railOpenWidth = 208,
    this.railSheetInset = 14,
    this.railSheetLeft = 36,
    this.floatingRightInset = 36,
    this.railSheetRadius = 20,
    this.railMarkSize = 24,
    this.railIconSize = 18,
    this.railRowHeight = 30,
    this.railFadeWidth = 72,
    this.menuPanelWidth = 300,
    this.contentLeft = 104,
    this.contentRightInset = 48,
    this.cardGap = 12,
    this.posterSize = const Size(100, 150),
    this.landscapeSize = const Size(176, 99),
    this.gridPosterSize = const Size(115, 172),
    this.gridRowPitch = 226,
    this.gridColumns = 8,
    this.collectionTileSize = const Size(268, 86),
    this.posterRadius = 6.25,
    this.landscapeRadius = 6.25,
    this.collectionRadius = 6.25,
    this.rowRadius = 8,
    this.tallRowRadius = 8,
    this.tabFocusRadius = 5,
    this.keyRadius = 6.25,
    this.panelRadius = 20,
    this.playTileRadius = 6.25,
    this.chipRadius = 3.1,
    this.tagHeight = 15,
    this.buttonHeight = 34,
    this.heroTitleSize = 46,
    this.heroLogoMaxHeight = 74,
    this.heroLogoMaxWidth = 340,
    this.heroArtHeight = 292,
    this.heroHeight = 254,
    this.captionGap = 6,
    this.useTitleLogos = true,
    this.posterQualityMode = NgPosterQualityMode.badgeEach,
    this.okPausesPlayer = true,
    this.focusMove = const Duration(milliseconds: 150),
    this.rowScroll = const Duration(milliseconds: 200),
    this.pageScroll = const Duration(milliseconds: 300),
    this.railToggle = const Duration(milliseconds: 250),
    this.railLabelFade = const Duration(milliseconds: 150),
    this.dim = const Duration(milliseconds: 150),
    this.panel = const Duration(milliseconds: 250),
    this.heroCrossfade = const Duration(milliseconds: 350),
    this.heroInterval = const Duration(seconds: 8),
    this.heroIdle = const Duration(seconds: 3),
    this.heroCycles = 2,
  }) : _focus = focus,
       _panelSurface = panelSurface;

  /// The values in use now (S2).
  static const NgTokens tv = NgTokens(
    base: NgObsidian.canvas,
    placeholder: Color(0xFF0F1115),
    panelSurface: Color(0xF20E1014),
    keyboardSurface: Color(0xF20E1014),
    textPrimary: NgObsidian.platinum,
    textBody: NgObsidian.textBody,
    textSecondary: NgObsidian.textSecondary,
    textTertiary: NgObsidian.textTertiary,
    textQuaternary: NgObsidian.textQuiet,
    accent: NgObsidian.platinum,
    accentInk: NgObsidian.canvas,
    watched: Color(0xFFA9BFA3),
    hairline: Color(0x1AF5F7FA),
    innerLine: Color(0x12FFFFFF),
    restFill: Color(0x15FFFFFF),
    restFillOverArt: Color(0x1FF5F7FA),
    currentFill: Color(0x1FF5F7FA),
    chosenFill: Color(0x29F5F7FA),
    underlay: Color(0x8C0B0D11),
    railDim: Color(0x94050608),
    sheetDim: Color(0x61050608),
    vignetteCentre: Color(0xFF0B0D11),
    vignetteMid: NgObsidian.canvas,
    vignetteEdge: NgObsidian.canvas,
    focus: NgFocusStyle.obsidian,
  );

  /// The tokens TV widgets paint with.
  static final _cache = Expando<NgTokens>();
  static NgTokens of(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<MonoTokens>();
    if (palette == null ||
        (palette.bg == MonoPalette.warm.bg &&
            palette.text == MonoPalette.warm.text &&
            palette.accent == MonoPalette.warm.accent)) {
      return tv;
    }
    return _cache[theme] ??= _fromPalette(palette, theme);
  }

  static NgTokens _fromPalette(MonoTokens p, ThemeData theme) {
    final light = theme.brightness == Brightness.light;
    final muted = p.textMuted;
    Color fill(double alpha) => p.text.withValues(alpha: alpha);
    return NgTokens(
      light: light,
      base: p.bg,
      placeholder: p.surface,
      panelSurface: p.surface.withValues(alpha: 0.97),
      keyboardSurface: p.surface,
      textPrimary: p.text,
      textBody: Color.lerp(p.text, muted, 0.4)!,
      textSecondary: Color.lerp(p.text, muted, 0.25)!,
      textTertiary: muted,
      textQuaternary: muted,
      accent: p.accent,
      accentInk: theme.colorScheme.onPrimary,
      watched: p.accent,
      hairline: p.outline,
      innerLine: fill(0.12),
      restFill: fill(0.08),
      restFillOverArt: p.surface.withValues(alpha: 0.86),
      currentFill: p.accent.withValues(alpha: 0.13),
      chosenFill: p.accent.withValues(alpha: 0.20),
      underlay: p.bg.withValues(alpha: light ? 0.92 : 0.62),
      railDim: tv.railDim,
      sheetDim: tv.sheetDim,
      vignetteCentre: p.surface,
      vignetteMid: p.bg,
      vignetteEdge: p.bg,
      focus: NgFocusStyle.obsidian._adjust(palette: p),
    );
  }

  final bool light;

  /// A sheet and its text must be painted from the same palette, even
  /// when the sheet floats over artwork or another page.
  Color surfaceFor(Color defaultSurface) => identical(this, tv) ? defaultSurface : panelSurface;

  /// Page background, the colour art fades into.
  final Color base;

  /// Static stand-in for art that has not loaded; never a shimmer.
  final Color placeholder;

  /// Thick glass without the blur (#1C1A18 at .95): rail sheet, menus, More, Sort & filter.
  final Color _panelSurface;

  /// Opaque when "Reduce transparency" is on.
  Color get panelSurface => NgPrefs.reduceTransparency ? _panelSurface.withValues(alpha: 1) : _panelSurface;

  /// The search keyboard panel: always the opaque fallback.
  final Color keyboardSurface;
  final Color textPrimary;
  final Color textBody;
  final Color textSecondary;
  final Color textTertiary;

  /// Rail icons at rest.
  final Color textQuaternary;

  /// Apricot: the focus ring and tint, progress, checks, the chosen-tab bar. Nothing else.
  final Color accent;

  /// Text on an apricot fill (only if Nick picks a filled focus), the switch knob.
  final Color accentInk;

  /// The sage tick on a chosen "Watched" pill.
  final Color watched;
  final Color hairline;

  /// 1 dp inside resting controls.
  final Color innerLine;

  /// A resting pill's, tile's or key's translucent fill; [restFillOverArt] on pictures.
  final Color restFill;
  final Color restFillOverArt;

  /// The current rail row, a chosen list row, the rail icon circle.
  final Color currentFill;

  /// A chosen pill ("Watched", "In watchlist").
  final Color chosenFill;

  /// Under every Play tile and action pill on detail pages.
  final Color underlay;

  /// Laid over the page while the rail sheet is open (rgba(12,11,10,.58)).
  final Color railDim;

  /// Laid over the page under Compare, More and Sort & filter (rgba(12,11,10,.38)).
  final Color sheetDim;

  /// The warm vignette: radial from 30% x / 0% y.
  final Color vignetteCentre;
  final Color vignetteMid;
  final Color vignetteEdge;

  /// How focus is drawn; swap the whole set to try another treatment.
  final NgFocusStyle _focus;

  /// Focus drawing; "Stronger focus outline" (NgPrefs) thickens the ring.
  NgFocusStyle get focus => NgPrefs.strongFocus ? _focus.stronger() : _focus;
  final String fontFamily;

  final double railRestWidth;
  final double railOpenWidth;

  /// The open rail floats as a sheet this far from the screen's top and bottom (S3: 14), with this radius.
  final double railSheetInset;

  /// Where the open rail sheet starts (S3: x 36).
  final double railSheetLeft;

  /// Floating surfaces (menus, side panels) end this far from the screen's right edge (S3: x 924).
  final double floatingRightInset;
  final double railSheetRadius;
  final double railMarkSize;
  final double railIconSize;
  final double railRowHeight;

  /// The fade to the right of the open rail sheet, so cut-off words beside it do not read.
  final double railFadeWidth;
  final double menuPanelWidth;

  /// Left edge of page content beside the rail (rail 64 + gutter 28).
  final double contentLeft;

  /// Safe distance kept from the right edge.
  final double contentRightInset;
  final double cardGap;

  /// Home posters (100 x 150) and Keep watching / episode cards (176 x 99).
  final Size posterSize;
  final Size landscapeSize;

  /// Library and search grid posters, 8 a row at a 102 x 189 pitch.
  final Size gridPosterSize;
  final double gridRowPitch;
  final int gridColumns;

  /// Collection and "search elsewhere" tiles.
  final Size collectionTileSize;
  final double posterRadius;
  final double landscapeRadius;
  final double collectionRadius;

  /// List rows under 36 dp (rail sheet, More, menus); [tallRowRadius] for rows 40 or taller.
  final double rowRadius;
  final double tallRowRadius;

  /// Tabs have no shape at rest; focused, this radius.
  final double tabFocusRadius;
  final double keyRadius;
  final double panelRadius;
  final double playTileRadius;

  /// Format tags: outline only.
  final double chipRadius;
  final double tagHeight;

  /// Action pills.
  final double buttonHeight;

  /// The spotlight title in text, when there is no logo art (never both).
  final double heroTitleSize;
  final double heroLogoMaxHeight;
  final double heroLogoMaxWidth;

  /// The Home art box height (960 x 292), fading into the vignette from 72% of its height.
  final double heroArtHeight;

  /// Where the spotlight ends and the first row begins.
  final double heroHeight;

  /// From a card's bottom edge to its first caption line.
  final double captionGap;

  /// Title logos on or off (a setting later: Appearance > Title logos).
  final bool useTitleLogos;

  /// Card P102 question 2 as Nick answered it (12-10): quality on every poster at rest, as badges on the art
  /// (variant b) by default.
  final NgPosterQualityMode posterQualityMode;

  /// Card P102 question 3, Nick 12-10: OK pauses in the player and shows the controls (R4 reads it).
  final bool okPausesPlayer;

  final Duration focusMove;
  final Duration rowScroll;
  final Duration pageScroll;
  final Duration railToggle;
  final Duration railLabelFade;

  /// Row-mates dim and recover, the rail dim fades.
  final Duration dim;
  final Duration panel;
  final Duration heroCrossfade;

  /// The spotlight rotates every [heroInterval] while focus is in the rows and the remote has been idle for
  /// [heroIdle]; it stops after [heroCycles] times round.
  final Duration heroInterval;
  final Duration heroIdle;
  final int heroCycles;

  /// The UI family at [size] / [height] in [color], tabular figures.
  TextStyle text(double size, double height, Color color, {FontWeight weight = FontWeight.w400}) => TextStyle(
    fontFamily: fontFamily,
    fontSize: size,
    height: height / size,
    color: color,
    fontWeight: weight,
    letterSpacing: size * -0.02, // Inter runs wider than the old Fira: a touch tighter keeps the S2 widths
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  /// Title text 46/48 700: the spotlight title when there is no logo.
  TextStyle get display => text(heroTitleSize, heroTitleSize + 2, textPrimary, weight: FontWeight.w700);

  /// Page titles 26/32 700 ("Movies", "Search Movies").
  TextStyle get pageTitle => text(26, 32, textPrimary, weight: FontWeight.w700);

  /// Panel titles 20/26 700.
  TextStyle get panelTitle => text(20, 26, textPrimary, weight: FontWeight.w700);

  /// Row titles 16/20 600.
  TextStyle get rowTitle => text(15, 20, textPrimary, weight: FontWeight.w600);

  /// Synopsis and descriptions, body 14/20.
  TextStyle get body => text(12.5, 18, textBody);

  /// The metadata line, meta 13/18 500.
  TextStyle get meta => text(10.75, 16, textSecondary, weight: FontWeight.w500);

  /// The clock, 13/18 600.
  TextStyle get clock => text(12.5, 18, textPrimary, weight: FontWeight.w500);

  /// Captions and hints 12/16 500.
  TextStyle get caption => text(9.5, 14, textSecondary, weight: FontWeight.w500);

  /// The quality line under a poster, 12/16 600.
  TextStyle qualityLine(Color color) => text(9.5, 14, color, weight: FontWeight.w600);

  /// Card caption title line 13/16 600.
  TextStyle captionTitle(Color color) => text(11.25, 15, color, weight: FontWeight.w600);

  /// Button labels 14/18, 600 resting and 700 focused.
  TextStyle buttonLabel(Color color, {required bool focused}) => text(12.5, 18, color, weight: FontWeight.w600);

  /// Tab labels 14/18: 500 resting, 600 chosen, 700 focused.
  TextStyle tabLabel(Color color, {required bool focused, required bool chosen}) => text(
    12,
    18,
    color,
    weight: focused
        ? FontWeight.w700
        : chosen
        ? FontWeight.w600
        : FontWeight.w500,
  );

  /// Format tags 11, 700.
  TextStyle tag(Color color) => text(8.2, 12, color, weight: FontWeight.w600);

  /// A-Z letters 12.7/600 (15% above the first size: too small at 10 ft).
  TextStyle alphaLetter(Color color) => text(12.7, 16, color, weight: FontWeight.w600);
}
