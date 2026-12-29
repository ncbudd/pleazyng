import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/ids.dart';
import '../../../media/media_item.dart';
import '../../../media/media_playlist.dart';
import '../../../services/music/music_playback_service.dart';
import '../../../utils/formatters.dart';
import '../../../utils/music_navigation.dart';
import '../../../utils/provider_extensions.dart';
import '../../../widgets/optimized_media_image.dart';
import '../../../widgets/watched_indicator.dart';
import '../kit/ng_glyph.dart';
import '../kit/ng_kit_theme.dart';
import '../onboarding/ng_onb_page.dart';
import '../theme/ng_tokens.dart';

/// Native S5 Obsidian Cinema Music Playlist Detail page matching NgAlbumPage's
/// two-column layout: square artwork + metadata + Play/Shuffle pills on the
/// left, clean numbered tracklist with active-track indicator on the right.
class NgMusicPlaylistPage extends StatefulWidget {
  const NgMusicPlaylistPage({super.key, required this.playlist});

  final MediaPlaylist playlist;

  @override
  State<NgMusicPlaylistPage> createState() => _NgMusicPlaylistPageState();
}

class _NgMusicPlaylistPageState extends State<NgMusicPlaylistPage> {
  List<MediaItem> _tracks = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final serverId = widget.playlist.serverId;
    if (serverId == null) {
      setState(() {
        _loading = false;
        _error = t.discover.noContentAvailable;
      });
      return;
    }
    try {
      final client = context.getMediaClientForServer(ServerId(serverId));
      final page = await client.fetchPlaylistPage(widget.playlist.id, start: 0, size: 500);
      if (!mounted) return;
      setState(() {
        _tracks = page.items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _play({MediaItem? startTrack, bool shuffle = false}) async {
    if (_tracks.isEmpty) return;
    await playTracks(
      context,
      tracks: _tracks,
      startTrack: startTrack ?? _tracks.first,
      shuffle: shuffle,
      playContext: MusicPlayContext(title: widget.playlist.title, kind: MusicPlayContextKind.playlist),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final music = context.watch<MusicPlaybackService?>();
    final playingKey = music?.currentTrack?.globalKey;
    final totalMs = _tracks.fold<int>(0, (acc, tr) => acc + (tr.durationMs ?? 0));
    final count = _tracks.isNotEmpty ? _tracks.length : (widget.playlist.leafCount ?? 0);
    final metaParts = <String>[
      t.ng.s3c.list.playlist,
      t.ng.s3c.list.songs(n: count),
      if (totalMs > 0) formatDurationTextual(totalMs),
    ];

    final artPath = widget.playlist.compositeImagePath ?? widget.playlist.thumbPath;
    final client = widget.playlist.serverId != null
        ? context.tryGetMediaClientForServer(ServerId(widget.playlist.serverId!))
        : null;

    return Scaffold(
      backgroundColor: tokens.base,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const Positioned(top: 24, right: 36, child: NgClock()),
          Padding(
            padding: const EdgeInsets.fromLTRB(56, 56, 56, 36),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Left column: cover art + title + action pills
                SizedBox(
                  width: 310,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: SizedBox(
                          width: 240,
                          height: 240,
                          child: artPath != null && artPath.isNotEmpty
                              ? OptimizedMediaImage.thumb(
                                  client: client,
                                  imagePath: artPath,
                                  width: 240,
                                  height: 240,
                                  fit: BoxFit.cover,
                                )
                              : ColoredBox(
                                  color: tokens.panelSurface,
                                  child: Center(child: NgGlyph('music', size: 52, color: tokens.textTertiary)),
                                ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        widget.playlist.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: NgKit.text(26, 32, tokens.textPrimary, weight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        metaParts.join(' · '),
                        style: NgKit.text(13.5, 18, tokens.textSecondary, weight: FontWeight.w500),
                      ),
                      const SizedBox(height: 20),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          _PlaylistPill(
                            autofocus: true,
                            glyph: 'play',
                            label: t.ng.s3c.list.play,
                            primary: true,
                            onPressed: () => unawaited(_play()),
                          ),
                          _PlaylistPill(
                            glyph: 'shuffle',
                            label: t.ng.s3c.list.shuffle,
                            onPressed: () => unawaited(_play(shuffle: true)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 40),
                // Right column: clean numbered tracklist
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: _loading
                        ? const Center(child: CircularProgressIndicator())
                        : _error != null
                        ? Center(
                            child: Text(
                              _error!,
                              style: NgKit.text(14, 20, tokens.textSecondary, weight: FontWeight.w500),
                            ),
                          )
                        : _tracks.isEmpty
                        ? Center(
                            child: Text(
                              t.ng.s3c.list.empty,
                              style: NgKit.text(14, 20, tokens.textSecondary, weight: FontWeight.w500),
                            ),
                          )
                        : ListView.separated(
                            itemCount: _tracks.length,
                            separatorBuilder: (_, _) => Divider(height: 1, thickness: 1, color: tokens.hairline),
                            itemBuilder: (context, index) {
                              final tr = _tracks[index];
                              final isPlaying = playingKey != null && playingKey == tr.globalKey;
                              return _PlaylistTrackRow(
                                item: tr,
                                number: (index + 1).toString().padLeft(2, '0'),
                                title: tr.displayTitle,
                                artist: tr.grandparentTitle ?? tr.parentTitle ?? '',
                                duration: tr.durationMs != null && tr.durationMs! > 0
                                    ? formatDurationTimestamp(Duration(milliseconds: tr.durationMs!))
                                    : '',
                                isPlaying: isPlaying,
                                onPressed: () => unawaited(_play(startTrack: tr)),
                              );
                            },
                          ),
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

class _PlaylistPill extends StatefulWidget {
  const _PlaylistPill({
    required this.glyph,
    required this.label,
    required this.onPressed,
    this.autofocus = false,
    this.primary = false,
  });

  final String glyph;
  final String label;
  final VoidCallback onPressed;
  final bool autofocus;
  final bool primary;

  @override
  State<_PlaylistPill> createState() => _PlaylistPillState();
}

class _PlaylistPillState extends State<_PlaylistPill> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final bg = _focused ? tokens.accent : (widget.primary ? tokens.currentFill : tokens.restFill);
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
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _focused ? Colors.transparent : tokens.hairline),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              NgGlyph(widget.glyph, size: 15, color: fg),
              const SizedBox(width: 8),
              Text(widget.label, style: NgKit.text(14, 18, fg, weight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlaylistTrackRow extends StatefulWidget {
  final MediaItem item;
  const _PlaylistTrackRow({
    required this.item,
    required this.number,
    required this.title,
    required this.artist,
    required this.duration,
    required this.isPlaying,
    required this.onPressed,
  });

  final String number;
  final String title;
  final String artist;
  final String duration;
  final bool isPlaying;
  final VoidCallback onPressed;

  @override
  State<_PlaylistTrackRow> createState() => _PlaylistTrackRowState();
}

class _PlaylistTrackRowState extends State<_PlaylistTrackRow> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final bg = _focused ? tokens.accent : Colors.transparent;
    final fg = _focused ? tokens.accentInk : (widget.isPlaying ? tokens.accent : tokens.textPrimary);
    final sub = _focused ? tokens.accentInk.withValues(alpha: 0.72) : tokens.textTertiary;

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
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
          child: Row(
            children: [
              SizedBox(
                width: 30,
                child: widget.isPlaying
                    ? NgGlyph('vol', size: 15, color: fg)
                    : Text(widget.number, style: NgKit.text(13, 18, sub, weight: FontWeight.w500)),
              ),
              const SizedBox(width: 8),
              WatchedCheck(item: widget.item),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NgKit.text(14.5, 20, fg, weight: FontWeight.w600),
                    ),
                    if (widget.artist.isNotEmpty)
                      Text(
                        widget.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NgKit.text(12, 16, sub, weight: FontWeight.w400),
                      ),
                  ],
                ),
              ),
              if (widget.duration.isNotEmpty)
                Text(widget.duration, style: NgKit.text(13, 18, sub, weight: FontWeight.w500)),
            ],
          ),
        ),
      ),
    );
  }
}
