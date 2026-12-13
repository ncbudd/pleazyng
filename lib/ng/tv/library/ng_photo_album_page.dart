import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/ids.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../navigation/tv_screen_hooks.dart';
import '../../../utils/formatters.dart';
import '../../../utils/provider_extensions.dart';
import '../../../widgets/optimized_media_image.dart';
import '../kit/ng_glyph.dart';
import '../kit/ng_kit_theme.dart';
import '../onboarding/ng_onb_page.dart';
import '../theme/ng_tokens.dart';

/// Native S5 Obsidian Cinema 4-column cinematic Photos & Home Videos grid
/// (replaces stock PhotoAlbumScreen on TV).
Widget? ngPhotoAlbum(BuildContext context, TvPhotoAlbumRequest request) => _NgPhotoAlbumPage(request: request);

class _NgPhotoAlbumPage extends StatelessWidget {
  const _NgPhotoAlbumPage({required this.request});

  final TvPhotoAlbumRequest request;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return Scaffold(
      backgroundColor: tokens.base,
      body: Padding(
        padding: const EdgeInsets.fromLTRB(56, 32, 56, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        request.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NgKit.text(28, 34, tokens.textPrimary, weight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${request.totalCount} items',
                        style: NgKit.text(13.5, 18, tokens.textSecondary, weight: FontWeight.w500),
                      ),
                    ],
                  ),
                ),
                if (request.onStartSlideshow != null) ...[
                  _SlideshowPill(onPressed: request.onStartSlideshow!),
                  const SizedBox(width: 24),
                ],
                const NgClock(),
              ],
            ),
            const SizedBox(height: 24),
            Expanded(
              child: request.loading && request.totalCount == 0
                  ? const Center(child: CircularProgressIndicator())
                  : request.error != null && request.totalCount == 0
                  ? Center(
                      child: Text(
                        request.error!,
                        style: NgKit.text(14, 20, tokens.textSecondary, weight: FontWeight.w500),
                      ),
                    )
                  : request.totalCount == 0
                  ? Center(
                      child: Text(
                        t.discover.noContentAvailable,
                        style: NgKit.text(14, 20, tokens.textSecondary, weight: FontWeight.w500),
                      ),
                    )
                  : GridView.builder(
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 4,
                        mainAxisSpacing: 18,
                        crossAxisSpacing: 18,
                        childAspectRatio: 16 / 10.6,
                      ),
                      itemCount: request.totalCount,
                      itemBuilder: (context, index) {
                        final item = request.itemAt(index);
                        if (item == null) {
                          request.onEnsureLoaded(index);
                          return DecoratedBox(
                            decoration: BoxDecoration(
                              color: tokens.panelSurface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: tokens.hairline),
                            ),
                          );
                        }
                        return _PhotoCard(
                          item: item,
                          autofocus: index == 0,
                          onPressed: () => request.onOpenItem(item),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SlideshowPill extends StatefulWidget {
  const _SlideshowPill({required this.onPressed});
  final VoidCallback onPressed;

  @override
  State<_SlideshowPill> createState() => _SlideshowPillState();
}

class _SlideshowPillState extends State<_SlideshowPill> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final bg = _focused ? tokens.accent : tokens.restFill;
    final fg = _focused ? tokens.accentInk : tokens.textPrimary;
    return Focus(
      onFocusChange: (f) {
        if (_focused != f) setState(() => _focused = f);
      },
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.select || event.logicalKey == LogicalKeyboardKey.enter)) {
          widget.onPressed();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onPressed,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _focused ? Colors.transparent : tokens.hairline),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              NgGlyph('play', size: 15, color: fg),
              const SizedBox(width: 8),
              Text('Slideshow', style: NgKit.text(13.5, 18, fg, weight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}

class _PhotoCard extends StatefulWidget {
  const _PhotoCard({required this.item, required this.autofocus, required this.onPressed});

  final MediaItem item;
  final bool autofocus;
  final VoidCallback onPressed;

  @override
  State<_PhotoCard> createState() => _PhotoCardState();
}

class _PhotoCardState extends State<_PhotoCard> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final item = widget.item;
    final client = item.serverId != null ? context.tryGetMediaClientForServer(ServerId(item.serverId!)) : null;
    final isVideo = item.kind == MediaKind.clip || item.kind == MediaKind.movie || item.kind == MediaKind.episode;
    final duration = isVideo && (item.durationMs ?? 0) > 0
        ? formatDurationTimestamp(Duration(milliseconds: item.durationMs!))
        : null;

    return Focus(
      autofocus: widget.autofocus,
      onFocusChange: (f) {
        if (_focused != f) setState(() => _focused = f);
      },
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.select || event.logicalKey == LogicalKeyboardKey.enter)) {
          widget.onPressed();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onPressed,
        child: AnimatedScale(
          scale: _focused ? 1.04 : 1.0,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _focused ? tokens.accent : tokens.hairline,
                      width: _focused ? 2.5 : 1,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        OptimizedMediaImage.thumb(
                          client: client,
                          imagePath: item.thumbPath,
                          fit: BoxFit.cover,
                        ),
                        if (duration != null)
                          Positioned(
                            right: 8,
                            bottom: 8,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                color: tokens.base.withValues(alpha: 0.78),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                duration,
                                style: NgKit.text(11, 14, tokens.textPrimary, weight: FontWeight.w600),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                item.displayTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NgKit.text(
                  12.5,
                  16,
                  _focused ? tokens.textPrimary : tokens.textSecondary,
                  weight: _focused ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
