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
import '../../core/prefs/ng_prefs.dart';
import '../focus/ng_focus_key.dart';
import '../focus/ng_focus_region.dart';
import '../focus/ng_focus_scope.dart';
import '../focus/ng_focus_target.dart';
import '../theme/ng_tokens.dart';
import '../parts/ng_fit_lines.dart';
import '../widgets/ng_dither_mask.dart';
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

/// The home spotlight positions (screen y, dp) on the 1200 x 675 canvas: the S2 home board's order and gaps, with
/// the logo box Nick settled on (12-10: up to 420 x 120, bottom-aligned on the meta line) and a two-line synopsis (S2).
abstract final class NgSpotlightLayout {
  /// The kicker sits 6 above the logo (or text title), whatever its height.
  static const double kickerGap = 6;

  /// The logo box: up to 420 wide and 120 tall, its bottom at y 150; narrow and tall logos cap at 120 tall.
  static const double logoMaxWidth = 420;
  static const double logoMaxHeight = 120;
  static const double logoBottom = 150;

  /// S2 gaps: meta 8 under the logo, synopsis 24 under the meta (two lines, 460 wide), pills 14 under the synopsis.
  static const double metaTop = 158;
  static const double synopsisTop = 182;
  static const double synopsisWidth = 460;
  static const int synopsisLines = 2;
  static const double pillsTop = 240;
  static const double marksTop = 272;

  /// Rows start here: the Keep watching title 24 under the pills (S2), its cards 26 lower.
  static const double height = 300;

  /// The size a logo of [aspect] (width / height) takes in the box.
  static Size logoSize(double aspect) {
    if (aspect <= 0) return const Size(logoMaxWidth, logoMaxHeight);
    final height = aspect * logoMaxHeight > logoMaxWidth ? logoMaxWidth / aspect : logoMaxHeight;
    return Size(height * aspect, height);
  }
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
      if (best?.resolution != null && best!.resolution != NgResolution.fullHd) ngResolutionWord(best.resolution!),
      if (best?.dynamicRange == NgDynamicRange.dolbyVision) t.fileInfo.dolbyVision,
      if (best?.dynamicRange == NgDynamicRange.hdr) t.videoSettings.hdr,
      if (best?.atmos ?? false) 'Atmos',
      if (best?.dtsX ?? false) 'DTS:X',
    ].take(3).toList();
    final meta = NgCaptions.heroMeta(item);
    final logo = NgPrefs.titleLogos ? item.clearLogoPath : null;
    final title = NgFitLines(
      item.displayTitle,
      maxLines: 2,
      style: tokens.display.copyWith(
        shadows: const [Shadow(color: Color(0x66000000), blurRadius: 10, offset: Offset(0, 2))],
      ),
    );
    final kickerText = Text(kicker, style: tokens.text(12, 16, tokens.textSecondary, weight: FontWeight.w600));
    // A failed logo or a text title: up to two lines in the logo box's width, shrunk to fit its height.
    final textTitle = ConstrainedBox(
      constraints: const BoxConstraints(
        maxWidth: NgSpotlightLayout.logoMaxWidth,
        maxHeight: NgSpotlightLayout.logoMaxHeight,
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.bottomLeft,
        child: SizedBox(width: NgSpotlightLayout.logoMaxWidth, child: title),
      ),
    );
    // Kicker, then the logo or title, stacked up from the logo box's bottom (y 150), so the kicker always sits just
    // above whatever height the logo takes.
    Widget column(Widget head) => Positioned(
      left: 0,
      bottom: NgSpotlightLayout.height - NgSpotlightLayout.logoBottom,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          kickerText,
          const SizedBox(height: NgSpotlightLayout.kickerGap),
          head,
        ],
      ),
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (tokens.useTitleLogos && logo != null && logo.isNotEmpty)
          // The logo's shape sizes it in the box once known; kicker and logo fade in together, so nothing jumps.
          Positioned.fill(
            child: NgLogoShape(
              path: logo,
              serverId: item.serverId,
              builder: (context, shape, aspect) {
                final size = NgSpotlightLayout.logoSize(aspect ?? 0);
                return AnimatedOpacity(
                  opacity: shape == null ? 0 : 1,
                  duration: const Duration(milliseconds: 200),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      column(
                        shape == NgLogoShapeKind.failed
                            ? textTitle
                            : SizedBox(
                                width: size.width,
                                height: size.height,
                                child: OptimizedMediaImage(
                                  client: context.watchArtworkClient(serverIdOrNull(item.serverId)),
                                  imagePath: logo,
                                  width: size.width,
                                  height: size.height,
                                  fit: BoxFit.contain,
                                  alignment: Alignment.bottomLeft,
                                  imageType: ImageType.heroLogo,
                                  errorWidget: (context, url, error) => textTitle,
                                ),
                              ),
                      ),
                    ],
                  ),
                );
              },
            ),
          )
        else
          column(textTitle),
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
          child: NgFitLines(item.summary?.trim() ?? '', maxLines: NgSpotlightLayout.synopsisLines, style: tokens.body),
        ),
      ],
    );
  }
}

/// The spotlight art, as the S2 home board draws it (12-10, the 16:9 box reverted): the backdrop full-bleed across
/// the top of the screen, behind the rail too, anchored right and 12% down. On the left it is the frost (the same
/// art blurred and darkened) under the S2 tone (.78 at the left edge, .55 at half the width, gone by 72%), so the
/// text column reads on a faint wash of the picture; between 52% and 72% the frost gives way to the sharp art; the
/// bottom dissolves into the page from 66% of the height. All of it through dithered masks ([NgHeroMasked]), so no
/// fade can band. No clock scrim (the clock carries its own shadow). With no backdrop, the poster on a blurred fill.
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

  /// The art box's height on the 1200 x 675 canvas (it spans the whole width).
  static const double boxHeight = 300;

  /// S2: the picture anchored right, 12% down.
  static const Alignment anchor = Alignment(1, -0.76);

  /// The frost: the art 240 px wide, blurred, saturation 1.2, brightness .45 (S2 surfaces).
  static const NgBlurRecipe frostRecipe = NgBlurRecipe(width: 240, sigma: 12, saturation: 1.2, brightness: 0.45);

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
                    layoutBuilder: (current, previous) =>
                        Stack(fit: StackFit.expand, children: [...previous, ?current]),
                    child: item == null
                        ? const SizedBox.expand()
                        : KeyedSubtree(key: ValueKey(item.globalKey), child: _art(context, item)),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _art(BuildContext context, MediaItem item) {
    final tokens = NgTokens.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        if (art != null) return NgHeroMasked(kind: NgHeroMaskKind.sharp, child: art!);
        final candidates = item.heroArtCandidates(containerAspectRatio: w / h);
        final path = candidates.isEmpty ? item.artPath : candidates.first;
        if (path == null || path.isEmpty) {
          return NgHeroMasked(
            kind: NgHeroMaskKind.sharp,
            child: _PosterFallback(item: item, height: h),
          );
        }
        final client = context.watchArtworkClient(serverIdOrNull(item.serverId));
        final frostUrl = MediaImageHelper.getOptimizedImageUrl(
          client: client,
          thumbPath: path,
          maxWidth: 480,
          maxHeight: 270,
          pixelRatio: 1,
          imageType: ImageType.art,
        );
        if (frostUrl.isNotEmpty) {
          NgClockTone.probe(
            frostUrl,
            MediaImageHelper.serverArtworkProvider(imageUrl: frostUrl, memWidth: 480, memHeight: 270),
            artHeight: h,
          );
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            if (frostUrl.isNotEmpty)
              NgHeroMasked(
                kind: NgHeroMaskKind.frost,
                child: NgPreBlurredImage(
                  cacheKey: frostUrl,
                  provider: MediaImageHelper.serverArtworkProvider(imageUrl: frostUrl, memWidth: 480, memHeight: 270),
                  recipe: frostRecipe,
                  alignment: anchor,
                ),
              ),
            NgHeroMasked(
              kind: NgHeroMaskKind.sharp,
              child: OptimizedMediaImage(
                client: client,
                imagePath: path,
                width: w,
                height: h,
                fit: BoxFit.cover,
                alignment: anchor,
                imageType: ImageType.art,
                fadeInDuration: tokens.heroCrossfade,
              ),
            ),
          ],
        );
      },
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

  /// Builds with the shape (null while unknown) and the logo's width / height (null when unknown).
  final Widget Function(BuildContext context, NgLogoShapeKind? shape, double? aspect) builder;

  /// Wide from 3:1 (S2-SPEC: the 74 box is for logos narrower than 3:1).
  static NgLogoShapeKind kindOf(double aspect) => aspect >= 3 ? NgLogoShapeKind.wide : NgLogoShapeKind.narrow;

  @override
  State<NgLogoShape> createState() => _NgLogoShapeState();
}

class _NgLogoShapeState extends State<NgLogoShape> {
  NgLogoShapeKind? _shape;
  double? _aspect;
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
      _aspect = null;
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
      if (h > 0) _aspect = w / h;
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
  Widget build(BuildContext context) => widget.builder(context, _shape, _aspect);
}
