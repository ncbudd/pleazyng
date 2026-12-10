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
import '../widgets/ng_surfaces.dart';
import 'ng_captions.dart';

/// Keys the spotlight hands back to Home.
enum NgSpotlightKey { down, play, details, menu }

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
      if (isPlay) {
        widget.onStep(-1);
        handled = true;
      } else {
        handled = _move(NgSpotlightKeys.play);
      }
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
    return NgFocusRegion(
      regionKey: NgSpotlightKeys.region,
      initial: NgSpotlightKeys.play,
      remembered: false,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            bottom: 18,
            child: AnimatedSwitcher(
              duration: tokens.heroCrossfade,
              layoutBuilder: (current, previous) =>
                  Stack(alignment: Alignment.bottomLeft, children: [...previous, ?current]),
              child: _SpotlightText(key: ValueKey(item.globalKey), item: item, kicker: widget.kicker(item)),
            ),
          ),
          Positioned(
            left: 0,
            bottom: 0,
            child: Row(
              children: [
                NgFocusTarget(
                  focusKey: NgSpotlightKeys.play,
                  onKeyEvent: (node, event) => _key(event, isPlay: true),
                  onFocusChange: (focused) => setState(() => _playFocused = focused),
                  child: GestureDetector(
                    onTap: () => widget.onKey(NgSpotlightKey.play),
                    child: NgPillButton(label: t.common.play, icon: Symbols.play_arrow_rounded, focused: _playFocused),
                  ),
                ),
                const SizedBox(width: 10),
                NgFocusTarget(
                  focusKey: NgSpotlightKeys.details,
                  onKeyEvent: (node, event) => _key(event, isPlay: false),
                  onFocusChange: (focused) => setState(() => _detailsFocused = focused),
                  child: GestureDetector(
                    onTap: () => widget.onKey(NgSpotlightKey.details),
                    child: NgPillButton(label: t.discover.findNext.details, focused: _detailsFocused),
                  ),
                ),
              ],
            ),
          ),
          if (picks.length > 1)
            Positioned(
              right: tokens.contentRightInset,
              bottom: 2,
              child: Row(
                children: [
                  for (var i = 0; i < picks.length; i++)
                    AnimatedContainer(
                      duration: tokens.heroCrossfade,
                      margin: const EdgeInsets.only(left: 4),
                      width: i == widget.index ? 16 : 6,
                      height: 4,
                      decoration: ShapeDecoration(
                        color: i == widget.index ? tokens.textPrimary : tokens.textPrimary.withValues(alpha: 0.28),
                        shape: const StadiumBorder(),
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
    final title = Text(item.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: tokens.display);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: Padding(
        padding: EdgeInsets.only(bottom: tokens.buttonHeight + 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(kicker, style: tokens.text(11, 14, tokens.textTertiary, weight: FontWeight.w600)),
            const SizedBox(height: 4),
            if (tokens.useTitleLogos && logo != null && logo.isNotEmpty)
              SizedBox(
                height: tokens.heroLogoMaxHeight,
                width: tokens.heroLogoMaxWidth,
                child: OptimizedMediaImage(
                  client: context.watchArtworkClient(serverIdOrNull(item.serverId)),
                  imagePath: logo,
                  width: tokens.heroLogoMaxWidth,
                  height: tokens.heroLogoMaxHeight,
                  fit: BoxFit.contain,
                  alignment: Alignment.bottomLeft,
                  imageType: ImageType.heroLogo,
                  errorWidget: (context, url, error) => Align(alignment: Alignment.bottomLeft, child: title),
                ),
              )
            else
              title,
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (meta.isNotEmpty) Text(meta, style: tokens.meta),
                for (final tag in tags) NgFormatTag(label: tag),
                if (format.any3D && best?.is3D != true)
                  Text(ngThreeDWord, style: tokens.text(12, 16, tokens.textTertiary)),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: 420,
              child: Text(item.summary?.trim() ?? '', maxLines: 2, overflow: TextOverflow.ellipsis, style: tokens.body),
            ),
          ],
        ),
      ),
    );
  }
}

/// The spotlight art window: from [left] to the right edge and from the top to [height], faded into the
/// page on the left and at the bottom so text never sits on the picture.
class NgSpotlightBackdrop extends StatelessWidget {
  const NgSpotlightBackdrop({super.key, required this.item, required this.left, required this.height, this.art});

  final MediaItem? item;
  final double left;
  final double height;

  /// Replaces the network backdrop (tests).
  final Widget? art;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final item = this.item;
    final base = tokens.base;
    return Positioned(
      left: left,
      top: 0,
      right: 0,
      height: height,
      child: IgnorePointer(
        child: AnimatedSwitcher(
          duration: tokens.heroCrossfade,
          child: item == null
              ? const SizedBox.expand()
              : Stack(
                  key: ValueKey(item.globalKey),
                  fit: StackFit.expand,
                  children: [
                    art ??
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final candidates = item.heroArtCandidates(
                              containerAspectRatio: constraints.maxWidth / constraints.maxHeight,
                            );
                            return OptimizedMediaImage(
                              client: context.watchArtworkClient(serverIdOrNull(item.serverId)),
                              imagePath: candidates.isEmpty ? item.artPath : candidates.first,
                              width: constraints.maxWidth,
                              height: constraints.maxHeight,
                              fit: BoxFit.cover,
                              alignment: Alignment.topCenter,
                              imageType: ImageType.art,
                              fadeInDuration: tokens.heroCrossfade,
                            );
                          },
                        ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            base,
                            base.withValues(alpha: 0.82),
                            base.withValues(alpha: 0.25),
                            base.withValues(alpha: 0),
                          ],
                          stops: const [0, 0.18, 0.46, 0.64],
                        ),
                      ),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [base.withValues(alpha: 0), base.withValues(alpha: 0.7), base],
                          stops: const [0.45, 0.78, 1],
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
