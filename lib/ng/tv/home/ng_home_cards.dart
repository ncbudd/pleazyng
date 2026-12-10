import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../media/ids.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../utils/media_image_helper.dart';
import '../../../utils/provider_extensions.dart';
import '../../../widgets/optimized_media_image.dart';
import '../../core/home/home_row.dart';
import '../focus/ng_focus_key.dart';
import '../focus/ng_focus_target.dart';
import '../theme/ng_tokens.dart';
import '../widgets/ng_surfaces.dart';
import 'ng_captions.dart';

/// Directional and action keys a card hands back to its row.
enum NgCardKey { left, right, up, down, select, play, menu }

/// One Home card: poster (caption only when focused) or landscape (caption always).
class NgHomeCard extends StatefulWidget {
  const NgHomeCard({
    super.key,
    required this.item,
    required this.shape,
    required this.focusKey,
    required this.onKey,
    this.onFocused,
    this.artwork,
  });

  final MediaItem item;
  final HomeCardShape shape;
  final NgFocusKey focusKey;

  /// Returns whether the row consumed the key.
  final bool Function(NgCardKey key) onKey;
  final VoidCallback? onFocused;

  /// Replaces the network artwork (tests).
  final Widget? artwork;

  /// Height a card takes under its row title, caption included.
  static double blockHeight(HomeCardShape shape, NgTokens tokens) => switch (shape) {
    HomeCardShape.poster => tokens.posterSize.height + 6 + 34,
    HomeCardShape.landscape => tokens.landscapeSize.height + 6 + 34,
  };

  static Size sizeOf(HomeCardShape shape, NgTokens tokens) =>
      shape == HomeCardShape.poster ? tokens.posterSize : tokens.landscapeSize;

  @override
  State<NgHomeCard> createState() => _NgHomeCardState();
}

class _NgHomeCardState extends State<NgHomeCard> {
  bool _focused = false;

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) {
      return SelectKeyUpSuppressor.consumeIfSuppressed(event) ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final repeat = event is KeyRepeatEvent;
    NgCardKey? mapped;
    if (key == LogicalKeyboardKey.arrowLeft) {
      mapped = NgCardKey.left;
    } else if (key == LogicalKeyboardKey.arrowRight) {
      mapped = NgCardKey.right;
    } else if (key == LogicalKeyboardKey.arrowUp) {
      mapped = NgCardKey.up;
    } else if (key == LogicalKeyboardKey.arrowDown) {
      mapped = NgCardKey.down;
    } else if (!repeat && key.isSelectKey) {
      mapped = NgCardKey.select;
    } else if (!repeat && (key == LogicalKeyboardKey.mediaPlay || key == LogicalKeyboardKey.mediaPlayPause)) {
      mapped = NgCardKey.play;
    } else if (!repeat && key.isContextMenuKey) {
      mapped = NgCardKey.menu;
    }
    if (mapped == null) return KeyEventResult.ignored;
    if (mapped == NgCardKey.select) SelectKeyUpSuppressor.suppressSelectUntilKeyUp();
    return widget.onKey(mapped) ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final size = NgHomeCard.sizeOf(widget.shape, tokens);
    final poster = widget.shape == HomeCardShape.poster;
    final progress = NgCaptions.progress(widget.item);
    return NgFocusTarget(
      focusKey: widget.focusKey,
      onKeyEvent: _handleKey,
      onFocusChange: (focused) {
        setState(() => _focused = focused);
        if (focused) widget.onFocused?.call();
      },
      child: GestureDetector(
        onTap: () => widget.onKey(NgCardKey.select),
        onLongPress: () => widget.onKey(NgCardKey.menu),
        child: SizedBox(
          width: size.width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              NgCardFrame(
                size: size,
                radius: poster ? tokens.posterRadius : tokens.landscapeRadius,
                focused: _focused,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    widget.artwork ?? _NgCardArt(item: widget.item, shape: widget.shape, size: size),
                    if (progress != null)
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: NgProgressBar(fraction: progress),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: size.width,
                height: 34,
                child: poster && !_focused && tokens.posterQualityLine
                    ? Align(
                        alignment: Alignment.topLeft,
                        child: Text(
                          NgCaptions.posterQuality(widget.item),
                          maxLines: 1,
                          style: tokens.text(12, 16, tokens.textSecondary, weight: FontWeight.w600),
                        ),
                      )
                    : !poster || _focused
                    ? OverflowBox(
                        alignment: Alignment.topLeft,
                        maxWidth: poster ? size.width * 2 : size.width,
                        maxHeight: 34,
                        child: SizedBox(
                          width: poster ? size.width * 2 : size.width,
                          height: 34,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                poster ? widget.item.displayTitle : NgCaptions.landscapeTitle(widget.item),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: tokens.captionTitle(tokens.textPrimary),
                              ),
                              Text(
                                poster ? NgCaptions.posterMeta(widget.item) : NgCaptions.landscapeMeta(widget.item),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: tokens.caption,
                              ),
                            ],
                          ),
                        ),
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NgCardArt extends StatelessWidget {
  const _NgCardArt({required this.item, required this.shape, required this.size});

  final MediaItem item;
  final HomeCardShape shape;
  final Size size;

  @override
  Widget build(BuildContext context) {
    final client = context.watchArtworkClient(serverIdOrNull(item.serverId));
    if (shape == HomeCardShape.poster) {
      return OptimizedMediaImage.poster(
        client: client,
        imagePath: item.posterThumb(),
        width: size.width,
        height: size.height,
      );
    }
    // Landscape: an episode still, else the title's backdrop.
    final path = item.thumbPath != null && item.kind == MediaKind.episode
        ? item.thumbPath
        : (item.artPath ?? item.thumbPath);
    return OptimizedMediaImage(
      client: client,
      imagePath: path,
      width: size.width,
      height: size.height,
      fit: BoxFit.cover,
      imageType: item.kind == MediaKind.episode ? ImageType.thumb : ImageType.art,
    );
  }
}
