import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/ids.dart';
import '../../../media/media_item.dart';
import '../../../utils/media_image_helper.dart';
import '../../../utils/provider_extensions.dart';
import '../../../widgets/optimized_media_image.dart';
import '../../core/media/ng_format.dart';
import '../focus/ng_focus_key.dart';
import '../focus/ng_focus_region.dart';
import '../focus/ng_focus_scope.dart';
import '../focus/ng_focus_target.dart';
import '../theme/ng_tokens.dart';
import '../widgets/ng_frost.dart';
import '../widgets/ng_surfaces.dart';
import 'ng_captions.dart';

/// Keys the spotlight hands back to Home.
enum NgSpotlightKey { down, left, play, details, menu }

/// Focus keys of the spotlight.
abstract final class NgSpotlightKeys {
  static final NgFocusKey region = NgFocusKey('home/hero');
  static final NgFocusKey play = region.child('play');
  static final NgFocusKey details = region.child('details');
}

/// The rotating spotlight text column: kicker, logo or title, meta line with tags, two lines of synopsis,
/// Play and Details. Its backdrop is [NgSpotlightBackdrop], drawn behind the whole page top.
class NgSpotlight extends StatefulWidget {
  const NgSpotlight({
    super.key,
    required this.picks,
    required this.index,
    required this.kicker,
    required this.onKey,
    required this.onStep,
  });

  final List<MediaItem> picks;
  final int index;
  final String Function(MediaItem item) kicker;

  /// Returns whether Home consumed the key.
  final bool Function(NgSpotlightKey key) onKey;

  /// Moves to the next (1) or previous (-1) pick.
  final void Function(int delta) onStep;

  @override
  State<NgSpotlight> createState() => _NgSpotlightState();
}

class _NgSpotlightState extends State<NgSpotlight> {
  bool _playFocused = false;
  bool _detailsFocused = false;

  KeyEventResult _key(KeyEvent event, {required bool isPlay}) {
    if (event is KeyUpEvent) {
      return SelectKeyUpSuppressor.consumeIfSuppressed(event) ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final repeat = event is KeyRepeatEvent;
    bool handled;
    if (key == LogicalKeyboardKey.arrowLeft) {
      // TV-SPEC 9: Left/Right past the buttons move to the previous or next pick.
      // S2: Left from Play opens the rail like every first column; only Right past Details changes the pick.
      handled = isPlay ? widget.onKey(NgSpotlightKey.left) : _move(NgSpotlightKeys.play);
    } else if (key == LogicalKeyboardKey.arrowRight) {
      if (isPlay) {
        handled = _move(NgSpotlightKeys.details);
      } else {
        widget.onStep(1);
        handled = true;
      }
    } else if (key == LogicalKeyboardKey.arrowDown) {
      handled = widget.onKey(NgSpotlightKey.down);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      handled = true;
    } else if (!repeat && key.isSelectKey) {
      SelectKeyUpSuppressor.suppressSelectUntilKeyUp();
      handled = widget.onKey(isPlay ? NgSpotlightKey.play : NgSpotlightKey.details);
    } else if (!repeat && (key == LogicalKeyboardKey.mediaPlay || key == LogicalKeyboardKey.mediaPlayPause)) {
      handled = widget.onKey(NgSpotlightKey.play);
    } else if (!repeat && key.isContextMenuKey) {
      handled = widget.onKey(NgSpotlightKey.menu);
    } else {
      return KeyEventResult.ignored;
    }
    return handled ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  bool _move(NgFocusKey key) {
    NgFocusScope.of(context).focus(key);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final picks = widget.picks;
    if (picks.isEmpty) return const SizedBox.shrink();
    final item = picks[widget.index.clamp(0, picks.length - 1)];
    final best = NgTitleFormat.of(item).best;
    final playLabel = best?.resolution != null && ngResolutionWord(best!.resolution!) == '4K'
        ? '${t.common.play} 4K'
        : t.common.play;
    // S2 home: every position is a screen y in dp (the spotlight starts at the top of the page); x 0 here is
    // the content edge (x 92 on screen).
    return NgFocusRegion(
      regionKey: NgSpotlightKeys.region,
      initial: NgSpotlightKeys.play,
      remembered: false,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: AnimatedSwitcher(
              duration: tokens.heroCrossfade,
              layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
              child: _SpotlightText(key: ValueKey(item.globalKey), item: item, kicker: widget.kicker(item)),
            ),
          ),
          Positioned(
            left: 0,
            top: NgSpotlightLayout.pillsTop,
            child: Row(
              children: [
                NgFocusTarget(
                  focusKey: NgSpotlightKeys.play,
                  onKeyEvent: (node, event) => _key(event, isPlay: true),
                  onFocusChange: (focused) => setState(() => _playFocused = focused),
                  child: GestureDetector(
                    onTap: () => widget.onKey(NgSpotlightKey.play),
                    child: NgPillButton(label: playLabel, icon: Symbols.play_arrow_rounded, focused: _playFocused),
                  ),
                ),
                const SizedBox(width: 10),
                NgFocusTarget(
                  focusKey: NgSpotlightKeys.details,
                  onKeyEvent: (node, event) => _key(event, isPlay: false),
                  onFocusChange: (focused) => setState(() => _detailsFocused = focused),
                  child: GestureDetector(
                    onTap: () => widget.onKey(NgSpotlightKey.details),
                    child: NgPillButton(
                      label: t.discover.findNext.details,
                      icon: Symbols.info_rounded,
                      iconFill: 0,
                      focused: _detailsFocused,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (picks.length > 1)
            Positioned(
              right: tokens.contentRightInset,
              top: NgSpotlightLayout.marksTop,
              child: Row(
                children: [
                  for (var i = 0; i < picks.length; i++)
                    AnimatedContainer(
                      duration: tokens.heroCrossfade,
                      margin: EdgeInsets.only(left: i == 0 ? 0 : 5),
                      width: 14,
                      height: 3,
                      decoration: BoxDecoration(
                        color: i == widget.index ? tokens.textPrimary : tokens.textPrimary.withValues(alpha: 0.38),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The S2 home spotlight positions (screen y, dp).
abstract final class NgSpotlightLayout {
  static const double kickerTop = 28;
  static const double logoTop = 46;
  static const double logoBottom = 110;
  static const double metaTop = 118;
  static const double synopsisTop = 142;
  static const double synopsisWidth = 460;
  static const double pillsTop = 194;
  static const double marksTop = 226;

  /// Rows start here: the Keep watching title at 254, its cards at 280.
  static const double height = 254;
}

class _SpotlightText extends StatelessWidget {
  const _SpotlightText({super.key, required this.item, required this.kicker});

  final MediaItem item;
  final String kicker;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final format = NgTitleFormat.of(item);
    final best = format.best;
    final tags = <String>[
      if (best?.resolution != null) ngResolutionWord(best!.resolution!),
      if (best?.dynamicRange == NgDynamicRange.dolbyVision) t.fileInfo.dolbyVision,
      if (best?.dynamicRange == NgDynamicRange.hdr) t.videoSettings.hdr,
      if (best?.atmos ?? false) 'Atmos',
      if (best?.dtsX ?? false) 'DTS:X',
    ].take(3).toList();
    final meta = NgCaptions.heroMeta(item);
    final logo = item.clearLogoPath;
    const logoHeight = NgSpotlightLayout.logoBottom - NgSpotlightLayout.logoTop;
    final title = Text(
      item.displayTitle,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: tokens.display.copyWith(
        shadows: const [Shadow(color: Color(0x66000000), blurRadius: 10, offset: Offset(0, 2))],
      ),
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: 0,
          top: NgSpotlightLayout.kickerTop,
          child: Text(kicker, style: tokens.text(12, 16, tokens.textSecondary, weight: FontWeight.w600)),
        ),
        // The logo sits bottom-left in its box; a text title ends on the same line (up to two lines, 480 wide).
        if (tokens.useTitleLogos && logo != null && logo.isNotEmpty)
          Positioned(
            left: 0,
            top: NgSpotlightLayout.logoTop,
            width: tokens.heroLogoMaxWidth,
            height: logoHeight,
            child: OptimizedMediaImage(
              client: context.watchArtworkClient(serverIdOrNull(item.serverId)),
              imagePath: logo,
              width: tokens.heroLogoMaxWidth,
              height: logoHeight,
              fit: BoxFit.contain,
              alignment: Alignment.bottomLeft,
              imageType: ImageType.heroLogo,
              errorWidget: (context, url, error) => Align(alignment: Alignment.bottomLeft, child: title),
            ),
          )
        else
          Positioned(
            left: 0,
            top: 0,
            width: 480,
            height: NgSpotlightLayout.logoBottom,
            child: Align(alignment: Alignment.bottomLeft, child: title),
          ),
        Positioned(
          left: 0,
          top: NgSpotlightLayout.metaTop,
          child: SizedBox(
            height: 18,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (meta.isNotEmpty) Text(meta, style: tokens.meta),
                if (tags.isNotEmpty) const SizedBox(width: 10),
                for (var i = 0; i < tags.length; i++) ...[
                  if (i > 0) const SizedBox(width: 5),
                  NgFormatTag(label: tags[i]),
                ],
                if (format.any3D && best?.is3D != true) ...[
                  const SizedBox(width: 9),
                  Text(ngThreeDWord, style: tokens.text(13, 18, tokens.textTertiary, weight: FontWeight.w500)),
                ],
              ],
            ),
          ),
        ),
        Positioned(
          left: 0,
          top: NgSpotlightLayout.synopsisTop,
          width: NgSpotlightLayout.synopsisWidth,
          child: Text(item.summary?.trim() ?? '', maxLines: 2, overflow: TextOverflow.ellipsis, style: tokens.body),
        ),
      ],
    );
  }
}

/// The spotlight art window: the backdrop sharp and at full colour, cover-fit to the full-height box and anchored
/// top right; over it only the tone layer (rgba(18,17,16,[toneLeft]) at the left to clear at 72%) and a soft
/// scrim under the clock; the box fades in from the left edge and out between 30% and 50% of its height into the page
/// vignette. No frost (Nick 12-10). With no backdrop, the poster: blurred fill plus the poster sharp.
class NgSpotlightBackdrop extends StatelessWidget {
  const NgSpotlightBackdrop({
    super.key,
    required this.item,
    required this.left,
    required this.height,
    this.art,
    this.toneLeft = 0.90,
    this.opacity = 1,
  });

  /// 1 at the top of the page, falling to 0 as the page scrolls past the spotlight.
  final double opacity;

  final MediaItem? item;
  final double left;
  final double height;

  /// Replaces the network backdrop (tests).
  final Widget? art;

  /// The tone at the left edge: .90 over light art, .78 over dark (S2 picks per board; .90 is the safe one).
  final double toneLeft;

  /// S2: anchored top right. In the full-height box a 16:9 backdrop only loses a strip at its left.
  static const Alignment _anchor = Alignment.topRight;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final item = this.item;
    const ink = Color(0xFF121110);
    return Positioned(
      left: left,
      top: 0,
      right: 0,
      height: height,
      child: IgnorePointer(
        child: opacity <= 0
            ? const SizedBox.shrink()
            : Opacity(
                opacity: opacity,
                child: ClipRect(
                  child: AnimatedSwitcher(
                    duration: tokens.heroCrossfade,
                    child: item == null
                        ? const SizedBox.expand()
                        : ShaderMask(
                            key: ValueKey(item.globalKey),
                            blendMode: BlendMode.dstIn,
                            shaderCallback: (rect) => const LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0xFF000000), Color(0xFF000000), Color(0x00000000)],
                              // Opaque to y 162, page colour by y 270: at the first row title (y 254) the art is under 15%.
                              stops: [0, 0.30, 0.50],
                            ).createShader(rect),
                            // And in from the left over the first 12%, so the box melts into the page's vignette with no
                            // step at the rail's edge.
                            child: ShaderMask(
                              blendMode: BlendMode.dstIn,
                              shaderCallback: (rect) => const LinearGradient(
                                colors: [Color(0x00000000), Color(0xFF000000)],
                                stops: [0, 0.12],
                              ).createShader(rect),
                              child: LayoutBuilder(
                                builder: (context, constraints) {
                                  final w = constraints.maxWidth;
                                  final h = constraints.maxHeight;
                                  final candidates = item.heroArtCandidates(containerAspectRatio: w / h);
                                  final path = candidates.isEmpty ? item.artPath : candidates.first;
                                  final client = context.watchArtworkClient(serverIdOrNull(item.serverId));
                                  final hasArt = path != null && path.isNotEmpty;
                                  final List<Widget> picture;
                                  if (art != null) {
                                    picture = [art!];
                                  } else if (hasArt) {
                                    // The backdrop at its own 16:9, sharp and at full colour, cover-fit to the full-height box (nothing
                                    // zoomed in). No frost over it: the left tone and the bottom fade carry the text (Nick 12-10: the
                                    // frost read as a grey veil over the hero art).
                                    picture = [
                                      OptimizedMediaImage(
                                        client: client,
                                        imagePath: path,
                                        width: w,
                                        height: h,
                                        fit: BoxFit.cover,
                                        alignment: _anchor,
                                        imageType: ImageType.art,
                                        fadeInDuration: tokens.heroCrossfade,
                                      ),
                                    ];
                                  } else {
                                    picture = [_PosterFallback(item: item, height: h)];
                                  }
                                  return Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      ...picture,
                                      DecoratedBox(
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            colors: [
                                              ink.withValues(alpha: toneLeft),
                                              ink.withValues(alpha: 0.55),
                                              ink.withValues(alpha: 0),
                                            ],
                                            stops: const [0, 0.5, 0.72],
                                          ),
                                        ),
                                      ),
                                      // Bright art under the clock: the tone reaches under it.
                                      const Align(
                                        alignment: Alignment.topRight,
                                        child: SizedBox(
                                          width: 320,
                                          height: 140,
                                          child: DecoratedBox(
                                            decoration: BoxDecoration(
                                              gradient: RadialGradient(
                                                center: Alignment.topRight,
                                                radius: 1.1,
                                                // Eased over seven stops so the falloff has no visible rings.
                                                colors: [
                                                  Color(0xE6121110),
                                                  Color(0xCC121110),
                                                  Color(0x9E121110),
                                                  Color(0x66121110),
                                                  Color(0x33121110),
                                                  Color(0x12121110),
                                                  Color(0x00121110),
                                                ],
                                                stops: [0, 0.2, 0.4, 0.6, 0.75, 0.9, 1],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),
                            ),
                          ),
                  ),
                ),
              ),
      ),
    );
  }
}

/// No backdrop: the poster blurred and dark across the box, and the poster itself, sharp, on the right.
class _PosterFallback extends StatelessWidget {
  const _PosterFallback({required this.item, required this.height});

  final MediaItem item;
  final double height;

  static const NgBlurRecipe _fill = NgBlurRecipe(width: 120, sigma: 8, saturation: 1.1, brightness: 0.5);

  @override
  Widget build(BuildContext context) {
    final path = item.posterThumb();
    if (path == null || path.isEmpty) return const SizedBox.expand();
    final client = context.watchArtworkClient(serverIdOrNull(item.serverId));
    final url = MediaImageHelper.getOptimizedImageUrl(
      client: client,
      thumbPath: path,
      maxWidth: 160,
      maxHeight: 240,
      pixelRatio: 1,
    );
    const posterHeight = 230.0;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (url.isNotEmpty)
          NgPreBlurredImage(
            cacheKey: url,
            provider: MediaImageHelper.serverArtworkProvider(imageUrl: url, memWidth: 160, memHeight: 240),
            recipe: _fill,
          ),
        Positioned(
          right: 64,
          top: 52,
          height: posterHeight,
          width: posterHeight * 2 / 3,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(NgTokens.of(context).chipRadius * 2),
            child: OptimizedMediaImage(
              client: client,
              imagePath: path,
              width: posterHeight * 2 / 3,
              height: posterHeight,
              fit: BoxFit.cover,
              imageType: ImageType.poster,
            ),
          ),
        ),
      ],
    );
  }
}
