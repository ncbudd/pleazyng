import '../../../providers/watch_state_store.dart';
import '../../../widgets/watched_indicator.dart';
import '../detail/ng_detail_parts.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/ids.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../providers/multi_server_provider.dart';
import '../../../utils/media_navigation_helper.dart' show MediaDetailLinkTarget;
import '../../../utils/media_image_helper.dart';
import '../../../utils/provider_extensions.dart';
import '../../../widgets/optimized_media_image.dart';
import '../../core/media/ng_format.dart';
import '../../core/prefs/ng_prefs.dart';
import '../focus/ng_focus_key.dart';
import '../focus/ng_focus_region.dart';
import '../focus/ng_focus_scope.dart';
import '../focus/ng_focus_target.dart';
import '../theme/ng_accent.dart';
import '../theme/ng_obsidian.dart';
import '../theme/ng_perf.dart';
import '../theme/ng_tokens.dart';
import '../parts/ng_fit_lines.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_kit_theme.dart' show NgKit;
import '../parts/ng_logo_glow.dart';
import '../widgets/ng_dither_mask.dart';
import '../widgets/ng_frost.dart';
import '../widgets/ng_surfaces.dart';
import 'ng_captions.dart';
import 'ng_detail_links.dart';

/// Which item's art the backdrop has on screen. The spotlight text follows it, so a new pick's logo and text appear
/// together with its art and never over the previous pick's picture (R9 P1).
class NgHeroSync extends ChangeNotifier {
  String? _readyKey;

  /// The [MediaItem.globalKey] whose art is showing (or settled: no art, or it failed).
  String? get readyKey => _readyKey;

  void ready(String? key) {
    if (key == _readyKey) return;
    _readyKey = key;
    notifyListeners();
  }
}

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
    this.showActions = true,
    this.actionsVisible = true,
    this.libraryMeta = false,
    this.logoMaxHeight = NgSpotlightLayout.logoMaxHeight,
    this.sync,
    this.bandMode = false,
    this.bandShift = NgSpotlightLayout.bandShift,
  });

  /// The hero follows focus through the rows (the pills are hidden): the text block drops to sit just above the
  /// focused row's title instead of leaving a gap under the synopsis (R9 P9).
  final bool bandMode;

  /// How far the text block drops in band mode (see [NgSpotlightLayout.bandShift]); the library hero lifts it so the
  /// synopsis keeps 16 dp above the first row's title.
  final double bandShift;

  /// When set, the text changes to a new item only once the backdrop reports that item's art as showing.
  final NgHeroSync? sync;

  final List<MediaItem> picks;
  final int index;
  final String Function(MediaItem item) kicker;

  /// Returns whether Home consumed the key.
  final bool Function(NgSpotlightKey key) onKey;

  /// Moves to the next (1) or previous (-1) pick.
  final void Function(int delta) onStep;

  /// Play and Details pills (Home). The library Recommended pages show the text column alone.
  final bool showActions;

  /// Whether the pills show: Home hides them while focus browses the rows (R7 G1); they stay built so Up returns
  /// to them.
  final bool actionsVisible;

  /// The library Recommended meta lines, and an episode's own title above them.
  final bool libraryMeta;

  /// The logo box's height; the library pages keep it under their tab row.
  final double logoMaxHeight;

  @override
  State<NgSpotlight> createState() => _NgSpotlightState();
}

class _NgSpotlightState extends State<NgSpotlight> {
  bool _playFocused = false;
  bool _detailsFocused = false;

  /// The item whose text is on screen: the current pick once its art is ready, until then the one before.
  MediaItem? _shown;

  /// The pick whose logo shape is known (so its title block is ready to draw): the text only changes to a pick
  /// once it is, so the old title is never replaced by an empty box that fills in a moment later.
  String? _headReadyKey;

  static bool _hasLogo(MediaItem item) => NgPrefs.titleLogos && (item.clearLogoPath ?? '').isNotEmpty;

  @override
  void initState() {
    super.initState();
    widget.sync?.addListener(_synced);
  }

  @override
  void didUpdateWidget(NgSpotlight oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sync != widget.sync) {
      oldWidget.sync?.removeListener(_synced);
      widget.sync?.addListener(_synced);
    }
  }

  @override
  void dispose() {
    widget.sync?.removeListener(_synced);
    super.dispose();
  }

  void _synced() {
    if (mounted) setState(() {});
  }

  KeyEventResult _key(KeyEvent event, {required bool isPlay}) {
    if (event is KeyUpEvent) {
      return SelectKeyUpSuppressor.consumeIfSuppressed(event) ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final repeat = event is KeyRepeatEvent;
    bool handled;
    if (key == LogicalKeyboardKey.arrowLeft) {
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
    final current = picks[widget.index.clamp(0, picks.length - 1)];
    final shown = _shown;
    final artReady =
        shown == null ||
        widget.sync == null ||
        widget.sync!.readyKey == current.globalKey ||
        shown.globalKey == current.globalKey;
    final headReady = shown == null || !_hasLogo(current) || _headReadyKey == current.globalKey;
    if (artReady && headReady) _shown = current;
    final item = _shown!;
    // The pick waiting for its art or logo: its logo's shape is learned off screen meanwhile.
    final waiting = item.globalKey == current.globalKey || !_hasLogo(current) ? null : current;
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
          if (waiting != null)
            Offstage(
              child: NgLogoShape(
                key: ValueKey('ng-head-${waiting.globalKey}'),
                path: waiting.clearLogoPath!,
                serverId: waiting.serverId,
                builder: (context, shape, aspect, dark) {
                  if (shape != null && _headReadyKey != waiting.globalKey) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) setState(() => _headReadyKey = waiting.globalKey);
                    });
                  }
                  return const SizedBox.shrink();
                },
              ),
            ),
          Positioned.fill(
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: widget.bandMode || !widget.showActions ? widget.bandShift : 0),
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              builder: (context, dy, child) => Transform.translate(offset: Offset(0, dy), child: child),
              child: AnimatedSwitcher(
                // Sequenced (R6 H5): the old text is gone by the half, then the new text fades in, so two logos or
                // titles never overlap. The art behind crossfades on its own.
                duration: const Duration(milliseconds: 240),
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation.drive(CurveTween(curve: const Interval(0.5, 1))),
                  child: child,
                ),
                layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
                child: _SpotlightText(
                  key: ValueKey(item.globalKey),
                  item: item,
                  kicker: widget.kicker(item),
                  logoMaxHeight: widget.logoMaxHeight,
                  libraryMeta: widget.libraryMeta,
                ),
              ),
            ),
          ),
          if (widget.showActions)
            Positioned(
              left: 0,
              top: NgSpotlightLayout.pillsTop,
              child: Opacity(
                opacity: widget.actionsVisible ? 1 : 0,
                child: Row(
                  children: [
                    NgFocusTarget(
                      focusKey: NgSpotlightKeys.play,
                      onKeyEvent: (node, event) => _key(event, isPlay: true),
                      onFocusChange: (focused) => setState(() => _playFocused = focused),
                      child: GestureDetector(
                        onTap: () => widget.onKey(NgSpotlightKey.play),
                        child: NgPillButton(
                          label: playLabel,
                          icon: Symbols.play_arrow_rounded,
                          focused: _playFocused,
                          primary: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 9),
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
                    if (picks.length > 1 && widget.actionsVisible) ...[
                      const SizedBox(width: 16),
                      NgIconButton(
                        icon: 'left',
                        name: MaterialLocalizations.of(context).previousPageTooltip,
                        size: tokens.buttonHeight,
                        onPressed: () => widget.onStep(-1),
                      ),
                      const SizedBox(width: 8),
                      for (var i = 0; i < picks.length; i++)
                        AnimatedContainer(
                          duration: NgPerf.reduced ? const Duration(milliseconds: 120) : tokens.heroCrossfade,
                          margin: EdgeInsets.only(left: i == 0 ? 0 : 5),
                          width: i == widget.index ? 19 : 10,
                          height: 2.2,
                          decoration: BoxDecoration(
                            color: i == widget.index ? tokens.textPrimary : tokens.textPrimary.withValues(alpha: 0.38),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      const SizedBox(width: 8),
                      NgIconButton(
                        icon: 'chev',
                        name: MaterialLocalizations.of(context).nextPageTooltip,
                        size: tokens.buttonHeight,
                        onPressed: () => widget.onStep(1),
                      ),
                    ],
                  ],
                ),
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
  static const double kickerGap = 4;

  /// The logo box: up to 420 wide and 100 tall (R9 P4: the kicker above it stays at or below y 30), its bottom at y 150.
  static const double logoMaxWidth = 525;
  static const double logoMaxHeight = 65;
  static const double logoBottom = 134;

  /// S2 gaps: meta 8 under the logo, synopsis 24 under the meta (two lines, 460 wide), pills 14 under the synopsis.
  static const double metaTop = 144;
  static const double synopsisTop = 166;
  static const double synopsisWidth = 460;
  static const int synopsisLines = 2;
  static const double pillsTop = 214;

  /// How far the text block drops in band mode: the synopsis then ends 16 above the focused row's title (y 300).
  static const double bandShift = 44;
  static const double marksTop = 240;

  /// Rows start here: the Keep watching title 24 under the pills (S2), its cards 26 lower.
  static const double height = 262;

  /// The size a logo of [aspect] (width / height) takes in the box.
  static Size logoSize(double aspect, {double maxHeight = logoMaxHeight}) {
    if (aspect <= 0) return Size(logoMaxWidth, maxHeight);
    final height = aspect * maxHeight > logoMaxWidth ? logoMaxWidth / aspect : maxHeight;
    return Size(height * aspect, height);
  }
}

class _SpotlightText extends StatelessWidget {
  const _SpotlightText({
    super.key,
    required this.item,
    required this.kicker,
    required this.logoMaxHeight,
    required this.libraryMeta,
  });

  final double logoMaxHeight;
  final bool libraryMeta;

  final MediaItem item;
  final String kicker;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final item = context.withFreshWatchState(this.item);
    final format = NgTitleFormat.of(item);
    final best = format.best;
    final rating = item.contentRating != null && item.contentRating!.trim().isNotEmpty
        ? item.contentRating!.trim()
        : null;
    // Hairline micro-badges after the meta text (S4): the certification, then 4K or HD, then the rest.
    final tags = <String>[
      ?rating,
      if (best?.resolution != null)
        best!.resolution == NgResolution.fullHd || best.resolution == NgResolution.hd
            ? 'HD'
            : ngResolutionWord(best.resolution!),
      if (best?.dynamicRange == NgDynamicRange.dolbyVision) t.fileInfo.dolbyVision,
      if (best?.dynamicRange == NgDynamicRange.hdr) t.videoSettings.hdr,
      if (best?.atmos ?? false) 'Atmos',
      if (best?.dtsX ?? false) 'DTS:X',
    ].take(5).toList();
    final meta = NgCaptions.heroMeta(item, library: libraryMeta, ratingInText: false);
    // An episode names itself above its meta line (library pages); the lines under it move down.
    final episodeTitle = libraryMeta && item.kind == MediaKind.episode && (item.title ?? '').isNotEmpty
        ? item.title
        : null;
    final shift = episodeTitle == null ? 0.0 : 20.0;
    final logo = NgPrefs.titleLogos ? item.clearLogoPath : null;
    final title = NgStepTitle(
      item.displayTitle,
      maxLines: 3,
      style: tokens.display.copyWith(
        shadows: const [Shadow(color: Color(0x66000000), blurRadius: 10, offset: Offset(0, 2))],
      ),
    );
    final kickerText = Text(kicker, style: tokens.text(12, 16, tokens.textSecondary, weight: FontWeight.w600));
    // A failed logo or a text title: up to two lines in the logo box's width, shrunk to fit its height.
    final textTitle = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: NgSpotlightLayout.logoMaxWidth, maxHeight: logoMaxHeight),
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
      // The library hero keeps its meta line clear of the logo (14 dp more than Home's 8).
      bottom: NgSpotlightLayout.height - NgSpotlightLayout.logoBottom + (libraryMeta ? 14 : 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (kicker.isNotEmpty) ...[kickerText, const SizedBox(height: NgSpotlightLayout.kickerGap)],
          NgDetailLink(item: item, target: MediaDetailLinkTarget.title, child: head),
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
              builder: (context, shape, aspect, dark) {
                final size = NgSpotlightLayout.logoSize(aspect ?? 0, maxHeight: logoMaxHeight);
                // The logo's box is reserved while its shape is learned; the logo fades in (no text first). The text
                // title appears only when the logo failed.
                return NgHeroHead(
                  state: NgHeroHead.stateOf(shape),
                  text: Stack(clipBehavior: Clip.none, children: [column(textTitle)]),
                  logo: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      column(
                        NgLogoLift(
                          dark: dark,
                          child: SizedBox(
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
                              // Never a box behind a logo while it loads (R9 P2): nothing, then the logo.
                              placeholder: (context, url) => const SizedBox.shrink(),
                              errorWidget: (context, url, error) => textTitle,
                            ),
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
        if (episodeTitle != null)
          Positioned(
            left: 0,
            top: NgSpotlightLayout.metaTop - 2,
            width: NgSpotlightLayout.synopsisWidth,
            child: NgDetailLink(
              item: item,
              target: MediaDetailLinkTarget.episode,
              child: Text(
                episodeTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tokens.text(
                  12,
                  16,
                  identical(tokens, NgTokens.tv) ? NgObsidian.platinumBright : tokens.textPrimary,
                  weight: FontWeight.w600,
                ),
              ),
            ),
          ),
        Positioned(
          left: 0,
          top: NgSpotlightLayout.metaTop + shift,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: NgSpotlightLayout.logoMaxWidth),
            child: SizedBox(
              height: 18,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  WatchedCheck(item: item),
                  if (meta.isNotEmpty)
                    Flexible(
                      child: NgEpisodeDetailLine(
                        item: item,
                        meta: meta,
                        // An episode's own line ("S1 E5 · Title") is the semibold subtitle of the stack (S4).
                        style: item.kind == MediaKind.episode && !libraryMeta
                            ? tokens.text(
                                11,
                                16,
                                identical(tokens, NgTokens.tv) ? NgObsidian.platinumBright : tokens.textPrimary,
                                weight: FontWeight.w600,
                              )
                            : tokens.meta,
                      ),
                    ),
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
        ),
        Positioned(
          left: 0,
          top: NgSpotlightLayout.synopsisTop + shift,
          width: NgSpotlightLayout.synopsisWidth,
          child: NgFitLines(
            ngHideSpoiler(item) ? '' : item.summary?.trim() ?? '',
            maxLines: NgSpotlightLayout.synopsisLines,
            style: tokens.body.copyWith(
              color: identical(tokens, NgTokens.tv) ? const Color(0xFFCFD7E3) : tokens.textBody,
              shadows: const [Shadow(color: Color(0xE6000000), blurRadius: 14, offset: Offset(0, 2))],
            ),
          ),
        ),
      ],
    );
  }
}

/// The spotlight art, as the S2 home board draws it: the backdrop full-bleed across the top of the screen, behind
/// the rail too, anchored right and 12% down. The left is the flat page (no blurred copy of the art behind the text);
/// the art dissolves into it across the width and into the page at the bottom.
/// All through one dithered mask ([NgHeroMasked]), so no fade can band and no edge of the picture shows. No clock
/// scrim (the mask carries a soft shade under the clock). With no backdrop, the poster on a blurred fill.
class NgSpotlightBackdrop extends StatefulWidget {
  const NgSpotlightBackdrop({
    super.key,
    required this.item,
    required this.left,
    required this.height,
    this.art,
    this.opacity = 1,
    this.neighbors = const [],
    this.sync,
  });

  /// Told which item's art is showing, so the spotlight text can follow it.
  final NgHeroSync? sync;

  /// 1 at the top of the page, falling to 0 as the page scrolls past the spotlight.
  final double opacity;

  final MediaItem? item;
  final double left;
  final double height;

  /// Replaces the network backdrop (tests).
  final Widget? art;

  /// Items whose art is fetched ahead (the cards either side of focus), so the next hero is ready when focus lands.
  final List<MediaItem> neighbors;

  /// The art box's height on the 1200 x 675 canvas (it spans the whole width).
  static const double boxHeight = 500;

  /// S2: the picture anchored right, 12% down.
  static const Alignment anchor = Alignment(1, -0.76);

  @override
  State<NgSpotlightBackdrop> createState() => _NgSpotlightBackdropState();
}

/// What the backdrop has on screen: the item and its decoded art.
class _ShownArt {
  const _ShownArt(this.key, this.provider);

  final String key;
  final ImageProvider? provider;
}

class _NgSpotlightBackdropState extends State<NgSpotlightBackdrop> {
  /// The art on screen. A new item's art replaces it only once decoded, so the hero never shows an empty box or a
  /// broken-image glyph while art loads (R7 R1): the previous art stays, then crossfades.
  _ShownArt? _shown;
  String? _wantKey;
  final Set<String> _ahead = {};

  ImageProvider? _providerFor(MediaItem item, String path, double w, double h) {
    final client = context.tryGetMediaClientForServer(serverIdOrNull(item.serverId));
    final pixelRatio = MediaImageHelper.artworkPixelRatio(context, imageType: ImageType.art);
    final url = MediaImageHelper.getOptimizedImageUrl(
      client: client,
      thumbPath: path,
      maxWidth: w,
      maxHeight: h,
      pixelRatio: pixelRatio,
      imageType: ImageType.art,
    );
    if (url.isEmpty) return null;
    final (memWidth, memHeight) = MediaImageHelper.getMemCacheDimensions(
      displayWidth: (w * pixelRatio).round(),
      displayHeight: (h * pixelRatio).round(),
      imageType: ImageType.art,
    );
    return MediaImageHelper.serverArtworkProvider(imageUrl: url, memWidth: memWidth, memHeight: memHeight);
  }

  List<String> _candidates(MediaItem item, double w, double h) {
    if (ngHideSpoiler(item)) {
      return [
        for (final path in [item.grandparentArtPath, item.grandparentThumbPath, item.parentThumbPath])
          if (path != null && path.isNotEmpty) path,
      ];
    }
    final c = item.heroArtCandidates(containerAspectRatio: w / h);
    return c.isEmpty && item.artPath != null && item.artPath!.isNotEmpty ? [item.artPath!] : c;
  }

  /// The decoded pixel width of [provider]'s image (already cached by a precache), or null.
  Future<int?> _decodedWidth(ImageProvider provider) {
    final done = Completer<int?>();
    final stream = provider.resolve(ImageConfiguration.empty);
    late ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        final width = info.image.width;
        info.dispose();
        stream.removeListener(listener);
        if (!done.isCompleted) done.complete(width);
      },
      onError: (_, _) {
        stream.removeListener(listener);
        if (!done.isCompleted) done.complete(null);
      },
    );
    stream.addListener(listener);
    return done.future.timeout(const Duration(seconds: 2), onTimeout: () => null);
  }

  /// Decodes [item]'s art and hands [onReady] the first candidate that loads at a usable size; a picture that decodes
  /// at under half the box's pixel width is only a last resort (a tiny image stretched across the hero looks soft and
  /// blocky, R9 P7), so the best of the rest is taken when every candidate is small. Null when none loads.
  Future<void> _load(MediaItem item, double w, double h, void Function(ImageProvider? provider) onReady) async {
    final pixelRatio = MediaImageHelper.artworkPixelRatio(context, imageType: ImageType.art);
    final wanted = w * pixelRatio * 0.5;
    ImageProvider? best;
    var bestWidth = -1;
    for (final path in _candidates(item, w, h)) {
      final provider = _providerFor(item, path, w, h);
      if (provider == null) continue;
      var ok = true;
      try {
        await precacheImage(provider, context, onError: (_, _) => ok = false);
      } catch (_) {
        ok = false;
      }
      if (!mounted) return;
      if (!ok) continue;
      final width = await _decodedWidth(provider) ?? 1 << 20;
      if (!mounted) return;
      if (width >= wanted) return onReady(provider);
      if (width > bestWidth) {
        best = provider;
        bestWidth = width;
      }
    }
    if (mounted) onReady(best);
  }

  void _want(MediaItem item, double w, double h) {
    final key = item.globalKey;
    if (_shown?.key == key) {
      _publish(key);
      return;
    }
    if (_wantKey == key) return;
    _wantKey = key;
    // A slow image never holds the text for long: after 2 s the text changes anyway.
    Timer(const Duration(seconds: 2), () {
      if (mounted && _wantKey == key) widget.sync?.ready(key);
    });
    unawaited(
      _load(item, w, h, (provider) {
        if (_wantKey != key) return; // focus moved on; a newer item is already being fetched
        _wantKey = null;
        if (provider == null && _shown != null) {
          widget.sync?.ready(key); // nothing loads: keep the art on screen, the text still moves on
          return;
        }
        final clockKey = '${item.globalKey}/clock';
        // The ambient bloom, the card underglow and the progress bars take the art's colour (debounced, cached).
        NgAccent.focus(key, provider, artHeight: h, onCorner: (value) => NgClockTone.publish(clockKey, value));
        setState(() => _shown = _ShownArt(key, provider));
        widget.sync?.ready(key);
      }),
    );
  }

  /// Reports [key] as showing, after this frame (it is called from build).
  void _publish(String? key) {
    final sync = widget.sync;
    if (sync == null || sync.readyKey == key) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) sync.ready(key);
    });
  }

  void _warm(double w, double h) {
    for (final item in widget.neighbors) {
      final key = item.globalKey;
      if (_shown?.key == key || !_ahead.add(key)) continue;
      final paths = _candidates(item, w, h);
      if (paths.isEmpty) continue;
      final provider = _providerFor(item, paths.first, w, h);
      if (provider != null) unawaited(precacheImage(provider, context, onError: (_, _) {}));
    }
    if (_ahead.length > 60) _ahead.clear();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final item = widget.item;
    context.watch<MultiServerProvider?>(); // a reconnect or profile change refetches
    return Positioned(
      left: widget.left,
      top: 0,
      right: 0,
      height: widget.height,
      child: IgnorePointer(
        child: widget.opacity <= 0
            ? const SizedBox.shrink()
            : Opacity(
                opacity: widget.opacity,
                child: ClipRect(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final w = constraints.maxWidth;
                      final h = constraints.maxHeight;
                      Widget? child;
                      if (widget.art != null && (item == null || !ngHideSpoiler(item))) {
                        if (item != null) {
                          _publish(item.globalKey);
                          child = KeyedSubtree(
                            key: ValueKey(item.globalKey),
                            child: NgHeroMasked(kind: NgHeroMaskKind.sharp, child: widget.art!),
                          );
                        }
                      } else if (item != null) {
                        if (_candidates(item, w, h).isEmpty) {
                          _publish(item.globalKey);
                          if (!ngHideSpoiler(item)) {
                            child = KeyedSubtree(
                              key: ValueKey('${item.globalKey}/poster'),
                              child: NgHeroMasked(
                                kind: NgHeroMaskKind.sharp,
                                child: _PosterFallback(item: item, height: h),
                              ),
                            );
                          }
                        } else {
                          _want(item, w, h);
                          _warm(w, h);
                          final shown = ngHideSpoiler(item) && _shown?.key != item.globalKey ? null : _shown;
                          if (shown?.provider != null) {
                            child = KeyedSubtree(
                              key: ValueKey(shown!.key),
                              child: NgHeroMasked(
                                kind: NgHeroMaskKind.sharp,
                                // The art holds still: no Ken Burns drift (Nick 12-12: "the hero image is moving
                                // around"); the only motion is the cross-fade to the next title's art.
                                child: RepaintBoundary(
                                  child: Image(
                                    image: shown.provider!,
                                    width: w,
                                    height: h,
                                    fit: BoxFit.cover,
                                    alignment: NgSpotlightBackdrop.anchor,
                                    filterQuality: MediaImageHelper.artworkFilterQuality(context, ImageType.art),
                                    excludeFromSemantics: true,
                                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                                  ),
                                ),
                              ),
                            );
                          }
                        }
                      }
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          AnimatedSwitcher(
                            duration: NgPerf.reduced ? const Duration(milliseconds: 120) : tokens.heroCrossfade,
                            layoutBuilder: (current, previous) =>
                                Stack(fit: StackFit.expand, children: [...previous, ?current]),
                            child: child ?? const SizedBox.expand(key: ValueKey('none')),
                          ),
                          // The three-layer scrim (top vignette, left editorial mask, bottom horizon) is baked into the
                          // art's dithered mask; this adds only a light extra shade behind the text column.
                          NgHeroScrims(base: tokens.base, textRight: tokens.contentLeft),
                        ],
                      );
                    },
                  ),
                ),
              ),
      ),
    );
  }
}

/// The scrims that keep text readable over bright art (Nick 12-11): the page colour at 82% behind the text column,
/// feathered out over 550 dp (the description's right edge sits inside it), and a soft shade 70 dp tall, 55% at the
/// top, behind the tabs and the clock. Eased in several stops, so neither shows an edge or bands.
class NgHeroScrims extends StatelessWidget {
  const NgHeroScrims({super.key, required this.base, required this.textRight});

  final Color base;

  /// The text column's left edge in the box (the scrim is solid up to it).
  final double textRight;

  static const double leftOpacity = 0.30;
  static const double leftFeather = 460;
  static const double topHeight = 0;
  static const double topOpacity = 0;

  /// Quintic smootherstep fall-off: 1 at [t] 0, 0 at 1, flat at both ends.
  static double fall(double t) {
    final x = t.clamp(0.0, 1.0);
    return 1 - x * x * x * (x * (x * 6 - 15) + 10);
  }

  static List<double> _ramp(int n) => [for (var i = 0; i <= n; i++) i / n];

  @override
  Widget build(BuildContext context) {
    final ramp = _ramp(10);
    final width = textRight + leftFeather;
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: width,
            // Its own bottom dissolves too (the last 40% of the box), so it never ends in a line.
            child: RepaintBoundary(
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (rect) => LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0, 0.6, for (final f in ramp.skip(1)) 0.6 + 0.4 * f],
                  colors: [
                    const Color(0xFFFFFFFF),
                    const Color(0xFFFFFFFF),
                    for (final f in ramp.skip(1)) Color.fromRGBO(255, 255, 255, fall(f)),
                  ],
                ).createShader(rect),
                child: DecoratedBox(
                  key: const ValueKey('ng-hero-scrim-left'),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      stops: [0, for (final f in ramp) (textRight + leftFeather * f) / width],
                      colors: [
                        base.withValues(alpha: leftOpacity),
                        for (final f in ramp) base.withValues(alpha: leftOpacity * fall(f)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (topHeight > 0)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: topHeight,
              child: DecoratedBox(
                key: const ValueKey('ng-hero-scrim-top'),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: ramp,
                    colors: [for (final f in ramp) base.withValues(alpha: topOpacity * fall(f))],
                  ),
                ),
              ),
            ),
        ],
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
              errorWidget: (context, url, error) => const SizedBox.shrink(),
            ),
          ),
        ),
      ],
    );
  }
}

/// What the hero's title shows (Nick 12-12: no text that snaps into the logo). The item names a logo, so the title is
/// that logo: nothing while its shape is being learned (the box is reserved), then the logo fades in; the text title
/// only stands in when the logo failed.
enum NgHeroHeadState { pending, text, logo }

/// The hero's title for an item that has a logo (the shape is learned from a small fetch that can take seconds on a
/// slow server; after 3 s it settles on the logo anyway).
class NgHeroHead extends StatelessWidget {
  const NgHeroHead({super.key, required this.state, required this.text, required this.logo});

  final NgHeroHeadState state;
  final Widget text;
  final Widget logo;

  static NgHeroHeadState stateOf(NgLogoShapeKind? shape) => switch (shape) {
    null => NgHeroHeadState.pending,
    NgLogoShapeKind.failed => NgHeroHeadState.text,
    _ => NgHeroHeadState.logo,
  };

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: NgKit.debugFreezeMotion ? Duration.zero : const Duration(milliseconds: 220),
    child: KeyedSubtree(
      key: ValueKey<NgHeroHeadState>(state),
      child: switch (state) {
        NgHeroHeadState.pending => const SizedBox.shrink(),
        NgHeroHeadState.text => text,
        NgHeroHeadState.logo => logo,
      },
    ),
  );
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
  final Widget Function(BuildContext context, NgLogoShapeKind? shape, double? aspect, bool dark) builder;

  /// Wide from 3:1 (S2-SPEC: the 74 box is for logos narrower than 3:1).
  static NgLogoShapeKind kindOf(double aspect) => aspect >= 3 ? NgLogoShapeKind.wide : NgLogoShapeKind.narrow;

  @override
  State<NgLogoShape> createState() => _NgLogoShapeState();
}

class _NgLogoShapeState extends State<NgLogoShape> {
  NgLogoShapeKind? _shape;
  double? _aspect;
  bool _dark = false;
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
      if (h > 0) _aspect = w / h;
      // A dark logo (average luminance of its visible pixels under 0.25) would vanish on the dark page: it gets a
      // soft light lift behind it (G12) and keeps its own shape.
      unawaited(
        ngLogoIsDark(info.image).then((dark) {
          info.dispose();
          _dark = dark;
          _settle(h > 0 ? NgLogoShape.kindOf(w / h) : NgLogoShapeKind.narrow);
        }),
      );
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
  Widget build(BuildContext context) => widget.builder(context, _shape, _aspect, _dark);
}
