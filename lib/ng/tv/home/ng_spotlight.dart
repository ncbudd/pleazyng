import 'dart:async';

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
    // the content edge (x 104 on screen).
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
                const SizedBox(width: 18),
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
  // S2 home board: kicker y 18, logo box 36 to 110 (74 tall, up to 340 wide), anchored bottom left.
  static const double kickerTop = 18;
  static const double logoTop = 36;

  /// A wide logo (3:1 or wider): kicker 28, box 46 to 110.
  static const double kickerTopWide = 28;
  static const double logoTopWide = 46;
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
    final title = Text(
      item.displayTitle,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: tokens.display.copyWith(
        shadows: const [Shadow(color: Color(0x66000000), blurRadius: 10, offset: Offset(0, 2))],
      ),
    );
    final kickerText = Text(kicker, style: tokens.text(12, 16, tokens.textSecondary, weight: FontWeight.w600));
    // A failed logo or a long text title: shrunk to fit the logo box (two lines at 480 wide were clipped mid-line).
    final fittedTitle = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.bottomLeft,
      child: SizedBox(width: 480, child: title),
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (tokens.useTitleLogos && logo != null && logo.isNotEmpty)
          // The logo's shape picks the S2 layout once it is known (narrow: kicker 18, box 36 to 110; wide, 3:1 or
          // more: kicker 28, box 46 to 110); kicker and logo fade in together, so nothing jumps.
          Positioned.fill(
            child: NgLogoShape(
              path: logo,
              serverId: item.serverId,
              builder: (context, shape) {
                final wide = shape == NgLogoShapeKind.wide;
                final top = wide ? NgSpotlightLayout.logoTopWide : NgSpotlightLayout.logoTop;
                final boxHeight = NgSpotlightLayout.logoBottom - top;
                return AnimatedOpacity(
                  opacity: shape == null ? 0 : 1,
                  duration: const Duration(milliseconds: 200),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        left: 0,
                        top: wide ? NgSpotlightLayout.kickerTopWide : NgSpotlightLayout.kickerTop,
                        child: kickerText,
                      ),
                      Positioned(
                        left: 0,
                        top: top,
                        width: tokens.heroLogoMaxWidth,
                        height: boxHeight,
                        child: shape == NgLogoShapeKind.failed
                            ? fittedTitle
                            : OptimizedMediaImage(
                                client: context.watchArtworkClient(serverIdOrNull(item.serverId)),
                                imagePath: logo,
                                width: tokens.heroLogoMaxWidth,
                                height: boxHeight,
                                fit: BoxFit.contain,
                                alignment: Alignment.bottomLeft,
                                imageType: ImageType.heroLogo,
                                errorWidget: (context, url, error) => fittedTitle,
                              ),
                      ),
                    ],
                  ),
                );
              },
            ),
          )
        else ...[
          Positioned(left: 0, top: NgSpotlightLayout.kickerTop, child: kickerText),
          // A text title: up to two lines at 480 wide, shrunk to fit the logo box (36 to 110) when longer.
          Positioned(
            left: 0,
            top: NgSpotlightLayout.logoTop,
            width: 480,
            height: NgSpotlightLayout.logoBottom - NgSpotlightLayout.logoTop,
            child: fittedTitle,
          ),
        ],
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

/// The spotlight art window (R2 decision, 12-10): the backdrop WHOLE and sharp in a 16:9 box at the top right of the
/// screen (x 480 to 960, y 0 to 270 dp), so the real cover art shows uncropped. Its left edge fades into the page
/// over 140 dp and its bottom is gone by y 240; the text column sits on the flat page, never on the art. A soft scrim
/// under the clock. With no backdrop, the poster sharp in the same box on a blurred fill. No frost (Nick 12-10).
class NgSpotlightBackdrop extends StatelessWidget {
  const NgSpotlightBackdrop({
    super.key,
    required this.item,
    required this.left,
    required this.height,
    this.art,
    this.opacity = 1,
  });

  /// 1 at the top of the page, falling to 0 as the page scrolls past the spotlight.
  final double opacity;

  final MediaItem? item;
  final double left;
  final double height;

  /// Replaces the network backdrop (tests).
  final Widget? art;

  /// The box: x 480 to 960 and y 0 to 270 on the 960 x 540 screen, exactly 16:9.
  static const double boxLeft = 480;
  static const double boxHeight = 270;

  /// A 16:9 backdrop fills the 16:9 box exactly; any other shape keeps its top right.
  static const Alignment _anchor = Alignment.topRight;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final item = this.item;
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
                              // In the 270 box: opaque to y 130, gone by y 240 (above the first row title at 254).
                              stops: [0, 0.48, 0.89],
                            ).createShader(rect),
                            // And in from the left over 140 dp, eased, so the box melts into the page with no edge.
                            child: ShaderMask(
                              blendMode: BlendMode.dstIn,
                              shaderCallback: (rect) => LinearGradient(
                                colors: const [
                                  Color(0x00000000),
                                  Color(0x1A000000),
                                  Color(0x59000000),
                                  Color(0xA6000000),
                                  Color(0xE6000000),
                                  Color(0xFF000000),
                                ],
                                stops: [
                                  for (final f in const [0.0, 0.2, 0.4, 0.6, 0.8, 1.0]) f * 140 / rect.width,
                                ],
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
                                    // The backdrop whole at its own 16:9, sharp and at full colour (Nick 12-10: show the cover art).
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

/// No backdrop: the poster blurred and dark across the box, and the poster itself, sharp, ending on x 912.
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
    const posterHeight = 190.0;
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
          right: 48,
          top: 14,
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

/// What [NgLogoShape] found: a logo narrower than 3:1, a wide one, or none (failed or too slow).
enum NgLogoShapeKind { narrow, wide, failed }

/// Fetches a small copy of a title logo to learn its shape, then builds with it; null while unknown. After 3 s
/// without an answer it settles on narrow so the logo still shows.
class NgLogoShape extends StatefulWidget {
  const NgLogoShape({super.key, required this.path, required this.serverId, required this.builder});

  final String path;
  final String? serverId;
  final Widget Function(BuildContext context, NgLogoShapeKind? shape) builder;

  /// Wide from 3:1 (S2-SPEC: the 74 box is for logos narrower than 3:1).
  static NgLogoShapeKind kindOf(double aspect) => aspect >= 3 ? NgLogoShapeKind.wide : NgLogoShapeKind.narrow;

  @override
  State<NgLogoShape> createState() => _NgLogoShapeState();
}

class _NgLogoShapeState extends State<NgLogoShape> {
  NgLogoShapeKind? _shape;
  ImageStream? _stream;
  ImageStreamListener? _listener;
  Timer? _timeout;
  String? _resolvedFor;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(NgLogoShape oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _shape = null;
      _resolve();
    }
  }

  void _resolve() {
    if (_resolvedFor == widget.path) return;
    _resolvedFor = widget.path;
    _stop();
    final client = context.tryGetMediaClientForServer(serverIdOrNull(widget.serverId));
    final url = MediaImageHelper.getOptimizedImageUrl(
      client: client,
      thumbPath: widget.path,
      maxWidth: 160,
      maxHeight: 80,
      pixelRatio: 1,
      imageType: ImageType.heroLogo,
    );
    if (client == null || url.isEmpty) {
      // No client to ask yet: show it in the narrow box and let the image widget find its own way.
      _shape = NgLogoShapeKind.narrow;
      return;
    }
    final stream = MediaImageHelper.serverArtworkProvider(
      imageUrl: url,
      memWidth: 160,
      memHeight: 80,
    ).resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener((info, _) {
      final w = info.image.width, h = info.image.height;
      info.dispose();
      _settle(h > 0 ? NgLogoShape.kindOf(w / h) : NgLogoShapeKind.narrow);
    }, onError: (_, _) => _settle(NgLogoShapeKind.failed));
    stream.addListener(listener);
    _stream = stream;
    _listener = listener;
    _timeout = Timer(const Duration(seconds: 3), () => _settle(NgLogoShapeKind.narrow));
  }

  void _settle(NgLogoShapeKind shape) {
    _timeout?.cancel();
    if (!mounted || _shape != null) return;
    setState(() => _shape = shape);
  }

  void _stop() {
    _timeout?.cancel();
    if (_stream != null && _listener != null) _stream!.removeListener(_listener!);
    _stream = null;
    _listener = null;
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _shape);
}
