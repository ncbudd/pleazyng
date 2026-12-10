import 'package:flutter/widgets.dart';

import '../theme/ng_tokens.dart';

/// The S3 additions to the S2 tokens (S3-KIT.md §0) and the measurements every kit part shares. Colours S2 already
/// names come from [NgTokens]; only what S2 had no word for lives here. All sizes are dp on the 960 x 540 screen.
abstract final class NgKit {
  /// The 5% safe area (Nick, fixed): every text and every focusable part sits inside x 48 to 912, y 27 to 513.
  static const double safeLeft = 48;
  static const double safeRight = 912;
  static const double safeTop = 27;
  static const double safeBottom = 513;

  /// Content edge beside the S3 rail (icons x 48 to 80).
  static const double railContentLeft = 104;

  /// Floating surfaces stop this far from the left and right screen edge and [surfaceInsetY] from top and bottom.
  static const double surfaceInsetX = 36;
  static const double surfaceInsetY = 14;

  static const Color error = Color(0xFFEC6A5E);
  static const Color errorTint = Color(0x3DEC6A5E);
  static const Color warning = Color(0xFFE3C27A);
  static const Color done = Color(0xFFA9BFA3);

  /// Any control while OK is held: rgba(242,180,142,.44) over the rest fill.
  static const Color pressedTint = Color(0x70F2B48E);
  static const Color disabledText = Color(0x8CA9A39A);
  static const Color disabledFill = Color(0x0AF6EFE7);
  static const Color disabledLine = Color(0x0DF6EFE7);

  /// A disabled row's focus ring: apricot at .45, no tint.
  static const Color disabledRing = Color(0x73F2B48E);

  /// Text fields, code boxes and the segmented track.
  static const Color field = Color(0x730C0B0A);
  static const Color fieldLine = Color(0x24F6EFE7);

  /// Side cards beside a list (server details, the household code): opaque #181715.
  static const Color sideCard = Color(0xFF181715);

  /// The page colour under a divider label ("or" on the Plex link page).
  static const Color dividerChip = Color(0xFF151312);

  /// The dim behind the PIN panel and other full-page panels: #0C0B0A at .62, solid (no gradient).
  static const Color panelDim = Color(0x9E0C0B0A);

  /// The ink of the short fade where a grid runs under the hint line.
  static const Color edgeInk = Color(0xFF0E0D0C);

  /// The settings pane (S3 §6): #1A1917 at .70 over the page, solid (no gradient).
  static const Color settingsPane = Color(0xB31A1917);

  /// The settings pane as it reads over the page: the ink of the fade at its clipped edge.
  static const Color settingsPaneInk = Color(0xFF1A1816);

  /// The thin line round a colour swatch.
  static const Color swatchLine = Color(0x40F6EFE7);

  /// Toasts, snackbars, banners, coach tips and avatar badges.
  static const Color opaqueChip = Color(0xFF26211E);
  static const Color opaqueChipLine = Color(0x1FF6EFE7);
  static const Color skeleton = Color(0xFF201C19);
  static const Color skeletonBand = Color(0xFF2A2420);

  /// Dialogs, keyboards and sheets over the plain page: fully opaque.
  static const Color dialogSurface = Color(0xFF1C1A18);

  /// Side panels and anything over video.
  static const Color playerSurface = Color(0xFF171513);

  /// Thick glass without a live blur, over art (one per screen).
  static const Color glassSurface = Color(0xF01C1A18);
  static const Color surfaceLine = Color(0x1AF6EFE7);

  /// The dim under a dialog (.58) and under a sheet or panel (.38).
  static const Color dialogDim = Color(0x940C0B0A);
  static const Color sheetDim = Color(0x610C0B0A);

  /// The QR tile and its modules.
  static const Color qrTile = Color(0xFFF6EFE7);
  static const Color qrInk = Color(0xFF121110);

  /// The eight warm avatar tones, picked by profile id.
  static const List<Color> avatarTones = [
    Color(0xFF5A4638),
    Color(0xFF4A5240),
    Color(0xFF5B3F45),
    Color(0xFF3F4E57),
    Color(0xFF6A5330),
    Color(0xFF4F4460),
    Color(0xFF3E534C),
    Color(0xFF614336),
  ];

  static const Curve ease = Cubic(0.2, 0, 0, 1);

  /// Tests and goldens set this so spinners, bars and skeletons draw their resting frame and never animate.
  static bool debugFreezeMotion = false;

  /// How long the pressed frame shows at least, so a tap is seen.
  static const Duration minPress = Duration(milliseconds: 80);

  /// The UI family at [size] with a CSS-style line [height] (leading split evenly above and below, as on the
  /// boards), in [color]. [tabular] turns on tabular figures (counts, times, codes).
  static TextStyle text(
    double size,
    double height,
    Color color, {
    FontWeight weight = FontWeight.w400,
    bool tabular = false,
  }) => TextStyle(
    fontFamily: NgTokens.tv.fontFamily,
    fontSize: size,
    height: height / size,
    leadingDistribution: TextLeadingDistribution.even,
    color: color,
    fontWeight: weight,
    letterSpacing: 0,
    decoration: TextDecoration.none,
    fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
  );

  /// A CSS box-shadow (`dx dy blur color`) as a Flutter shadow: CSS blur B is a Gaussian of sigma B / 2.
  static BoxShadow cssShadow(double dx, double dy, double blur, Color color, {double spread = 0}) => BoxShadow(
    color: color,
    offset: Offset(dx, dy),
    blurRadius: blur <= 0 ? 0 : ((blur / 2) - 0.5) / 0.57735,
    spreadRadius: spread,
  );

  /// The black lift under a focused control: 0 10 24 rgba(0,0,0,.5).
  static List<BoxShadow> get lift => [cssShadow(0, 10, 24, const Color(0x80000000))];

  /// The lift under a focused card or profile avatar: 0 16 32 rgba(0,0,0,.6).
  static List<BoxShadow> get cardLift => [cssShadow(0, 16, 32, const Color(0x99000000))];

  /// The shadow under a dialog or sheet: 0 24 60 rgba(0,0,0,.45).
  static List<BoxShadow> get surfaceShadow => [cssShadow(0, 24, 60, const Color(0x73000000))];

  /// The shadow under a toast: 0 12 32 rgba(0,0,0,.55).
  static List<BoxShadow> get toastShadow => [cssShadow(0, 12, 32, const Color(0x8C000000))];
}

/// What a kit part shows: the S3 states (S3-KIT.md §1). Focus, press and disabled come from interaction; chosen,
/// destructive and error are data.
@immutable
class NgPartState {
  const NgPartState({
    this.focused = false,
    this.pressed = false,
    this.disabled = false,
    this.chosen = false,
    this.destructive = false,
  });

  static const NgPartState rest = NgPartState();
  static const NgPartState focus = NgPartState(focused: true);
  static const NgPartState press = NgPartState(focused: true, pressed: true);
  static const NgPartState off = NgPartState(disabled: true);

  final bool focused;

  /// Shown while OK is down (the ring stays, the tint deepens, scale returns to 1).
  final bool pressed;
  final bool disabled;

  /// A state of the data ("Watched", the current choice); can be focused too.
  final bool chosen;

  /// Coral label and icon at rest; focused, a coral tint under the apricot ring.
  final bool destructive;

  /// Focused or pressed: the ring shows.
  bool get ringed => focused || pressed;

  NgPartState copyWith({bool? focused, bool? pressed, bool? disabled, bool? chosen, bool? destructive}) => NgPartState(
    focused: focused ?? this.focused,
    pressed: pressed ?? this.pressed,
    disabled: disabled ?? this.disabled,
    chosen: chosen ?? this.chosen,
    destructive: destructive ?? this.destructive,
  );

  @override
  bool operator ==(Object other) =>
      other is NgPartState &&
      other.focused == focused &&
      other.pressed == pressed &&
      other.disabled == disabled &&
      other.chosen == chosen &&
      other.destructive == destructive;

  @override
  int get hashCode => Object.hash(focused, pressed, disabled, chosen, destructive);
}

/// The fill of a control in [state] over [rest]: the apricot tint (focused) or the deeper pressed tint laid over
/// the rest fill, the chosen fill, the disabled fill, or [rest].
Color ngControlFill(NgPartState state, {required Color rest, Color? chosen}) {
  final tokens = NgTokens.tv;
  if (state.disabled) return NgKit.disabledFill;
  final base = state.chosen ? (chosen ?? tokens.chosenFill) : rest;
  if (state.pressed) return Color.alphaBlend(NgKit.pressedTint, base);
  if (state.focused) {
    if (state.destructive) return Color.alphaBlend(NgKit.errorTint, base);
    return Color.alphaBlend(tokens.focus.fill, base);
  }
  return base;
}

/// A Container that draws its [decoration] without adding the decoration's border width to [padding]. The boards
/// draw lines and inside rings as inset box shadows, which never move content; Flutter's Container would push the
/// content in by the line width.
class NgBox extends StatelessWidget {
  const NgBox({
    super.key,
    this.width,
    this.height,
    this.padding,
    this.decoration,
    this.foregroundDecoration,
    this.alignment,
    this.constraints,
    this.child,
  });

  final double? width;
  final double? height;
  final EdgeInsetsGeometry? padding;
  final Decoration? decoration;
  final Decoration? foregroundDecoration;
  final AlignmentGeometry? alignment;
  final BoxConstraints? constraints;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    Widget? current = child;
    if (current != null && alignment != null) current = Align(alignment: alignment!, child: current);
    if (padding != null) current = Padding(padding: padding!, child: current);
    current ??= const SizedBox.shrink();
    if (decoration != null) current = DecoratedBox(decoration: decoration!, child: current);
    if (foregroundDecoration != null) {
      current = DecoratedBox(
        decoration: foregroundDecoration!,
        position: DecorationPosition.foreground,
        child: current,
      );
    }
    final c = constraints;
    if (width != null || height != null) {
      current = ConstrainedBox(
        constraints: (c ?? const BoxConstraints()).tighten(width: width, height: height),
        child: current,
      );
    } else if (c != null) {
      current = ConstrainedBox(constraints: c, child: current);
    }
    return current;
  }
}
