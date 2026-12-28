import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../i18n/strings.g.dart';
import '../../../navigation/tv_screen_hooks.dart';
import '../../../widgets/watched_indicator.dart';
import '../kit/ng_glyph.dart';
import '../kit/ng_kit_theme.dart';
import '../onboarding/ng_onb_page.dart';
import '../theme/ng_tokens.dart';

/// Native S5 Obsidian Cinema full-bleed IPTV VOD detail page (movies & series)
/// replacing stock IptvVodDetailsScreen on TV.
Widget? ngIptvVodDetail(BuildContext context, TvIptvVodDetailRequest request) => _NgIptvVodDetailPage(request: request);

class _NgIptvVodDetailPage extends StatelessWidget {
  const _NgIptvVodDetailPage({required this.request});

  final TvIptvVodDetailRequest request;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final size = MediaQuery.sizeOf(context);
    final art = request.backdropUrl ?? request.posterUrl;

    return Scaffold(
      backgroundColor: tokens.base,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (art != null && art.isNotEmpty)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: size.height * 0.72,
              child: Image.network(
                art,
                width: size.width,
                height: size.height * 0.72,
                fit: BoxFit.cover,
                cacheWidth: 1280,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [
                    tokens.base.withValues(alpha: 0.96),
                    tokens.base.withValues(alpha: 0.78),
                    tokens.base.withValues(alpha: 0.28),
                  ],
                  stops: const [0.0, 0.48, 1.0],
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, tokens.base.withValues(alpha: 0.65), tokens.base],
                  stops: const [0.0, 0.56, 0.86],
                ),
              ),
            ),
          ),
          const Positioned(top: 24, right: 36, child: NgClock()),
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(56, 72, 56, 48),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  children: [
                    _VodBadge(label: 'IPTV VOD'),
                    if (request.watched) const WatchedBadge(),
                    if (request.codecBadge != null && request.codecBadge!.isNotEmpty)
                      _VodBadge(label: request.codecBadge!.toUpperCase()),
                  ],
                ),
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: size.width * 0.58),
                  child: Text(
                    request.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: NgKit.text(38, 44, tokens.textPrimary, weight: FontWeight.w700),
                  ),
                ),
                if (request.metaLine.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(request.metaLine, style: NgKit.text(14, 19, tokens.textSecondary, weight: FontWeight.w500)),
                ],
                if (request.plot != null && request.plot!.trim().isNotEmpty) ...[
                  const SizedBox(height: 14),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: size.width * 0.54),
                    child: Text(
                      request.plot!.trim(),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: NgKit.text(14.5, 22, tokens.textSecondary, weight: FontWeight.w400),
                    ),
                  ),
                ],
                if (request.onPlayMovie != null) ...[
                  const SizedBox(height: 24),
                  _VodActionPill(
                    autofocus: true,
                    glyph: 'play',
                    label: request.playing ? t.common.loading : t.iptv.play,
                    onPressed: request.playing ? null : request.onPlayMovie,
                  ),
                ],
                if (request.loading) ...[
                  const SizedBox(height: 36),
                  const CircularProgressIndicator(),
                ] else if (request.seasons.isNotEmpty) ...[
                  const SizedBox(height: 30),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      for (final s in request.seasons)
                        _SeasonChip(
                          watched: request.watchedSeasons.contains(s),
                          label: 'Season $s',
                          selected: s == request.selectedSeason,
                          autofocus: request.onPlayMovie == null && s == request.selectedSeason,
                          onPressed: () => request.onSelectSeason?.call(s),
                        ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    height: 176,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: request.episodes.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 14),
                      itemBuilder: (_, i) => _VodEpisodeCard(episode: request.episodes[i]),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _VodBadge extends StatelessWidget {
  const _VodBadge({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: tokens.restFill,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: tokens.hairline),
      ),
      child: Text(label, style: NgKit.text(11.5, 14, tokens.textPrimary, weight: FontWeight.w600)),
    );
  }
}

class _VodActionPill extends StatefulWidget {
  const _VodActionPill({required this.glyph, required this.label, required this.onPressed, this.autofocus = false});

  final String glyph;
  final String label;
  final VoidCallback? onPressed;
  final bool autofocus;

  @override
  State<_VodActionPill> createState() => _VodActionPillState();
}

class _VodActionPillState extends State<_VodActionPill> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final bg = _focused ? tokens.accent : tokens.currentFill;
    final fg = _focused ? tokens.accentInk : tokens.textPrimary;

    return Focus(
      autofocus: widget.autofocus,
      onFocusChange: (f) {
        if (_focused != f) setState(() => _focused = f);
      },
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            widget.onPressed != null &&
            (event.logicalKey == LogicalKeyboardKey.select || event.logicalKey == LogicalKeyboardKey.enter)) {
          widget.onPressed!();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onPressed,
        child: AnimatedScale(
          scale: _focused ? 1.04 : 1.0,
          duration: const Duration(milliseconds: 140),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 13),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _focused ? Colors.transparent : tokens.hairline),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                NgGlyph(widget.glyph, size: 16, color: fg),
                const SizedBox(width: 8),
                Text(widget.label, style: NgKit.text(14.5, 19, fg, weight: FontWeight.w600)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SeasonChip extends StatefulWidget {
  final bool watched;
  const _SeasonChip({
    required this.watched,
    required this.label,
    required this.selected,
    required this.autofocus,
    required this.onPressed,
  });

  final String label;
  final bool selected;
  final bool autofocus;
  final VoidCallback onPressed;

  @override
  State<_SeasonChip> createState() => _SeasonChipState();
}

class _SeasonChipState extends State<_SeasonChip> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final bg = _focused ? tokens.accent : (widget.selected ? tokens.currentFill : tokens.restFill);
    final fg = _focused ? tokens.accentInk : tokens.textPrimary;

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
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: _focused ? Colors.transparent : tokens.hairline),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.watched) const Padding(padding: EdgeInsetsDirectional.only(end: 6), child: WatchedBadge()),
              Text(widget.label, style: NgKit.text(13.5, 18, fg, weight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}

class _VodEpisodeCard extends StatefulWidget {
  const _VodEpisodeCard({required this.episode});
  final TvIptvVodEpisode episode;

  @override
  State<_VodEpisodeCard> createState() => _VodEpisodeCardState();
}

class _VodEpisodeCardState extends State<_VodEpisodeCard> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return Focus(
      onFocusChange: (f) {
        if (_focused != f) setState(() => _focused = f);
      },
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.select || event.logicalKey == LogicalKeyboardKey.enter)) {
          widget.episode.onPlay();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.episode.onPlay,
        child: SizedBox(
          width: 214,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                height: 118,
                width: 214,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _focused ? tokens.accent : tokens.hairline, width: _focused ? 2.5 : 1),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: CompletedArtwork(
                    finished: widget.episode.watched,
                    child: widget.episode.thumbUrl != null && widget.episode.thumbUrl!.isNotEmpty
                        ? Image.network(
                            widget.episode.thumbUrl!,
                            fit: BoxFit.cover,
                            cacheWidth: 428,
                            errorBuilder: (_, _, _) => ColoredBox(
                              color: tokens.panelSurface,
                              child: Center(child: NgGlyph('film', size: 24, color: tokens.textTertiary)),
                            ),
                          )
                        : ColoredBox(
                            color: tokens.panelSurface,
                            child: Center(child: NgGlyph('film', size: 24, color: tokens.textTertiary)),
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                widget.episode.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NgKit.text(13, 18, tokens.textPrimary, weight: FontWeight.w600),
              ),
              if (widget.episode.subtitle.isNotEmpty)
                Text(
                  widget.episode.subtitle,
                  maxLines: 1,
                  style: NgKit.text(11.5, 16, tokens.textTertiary, weight: FontWeight.w500),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
