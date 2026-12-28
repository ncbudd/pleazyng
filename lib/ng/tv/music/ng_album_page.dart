import 'dart:async';

import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../widgets/watched_indicator.dart';
import '../../core/music/ng_music_model.dart';
import '../debug/ng_legacy_detector.dart';
import '../kit/ng_buttons.dart';
import 'ng_music_menu.dart';
import '../kit/ng_glyph.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_rows.dart';
import '../kit/ng_states.dart';
import '../onboarding/ng_onb_page.dart';
import '../theme/ng_tokens.dart';
import 'ng_music_parts.dart';

/// What the album page does besides drawing. The app version plays through Keith's music service, runs his
/// download rules and item menu; tests record the calls.
abstract class NgAlbumActions {
  const NgAlbumActions();

  Future<void> play(BuildContext context, NgAlbumData data, {bool shuffle = false});

  Future<void> playTrack(BuildContext context, NgAlbumData data, MediaItem track);

  /// Queues the album, or asks before deleting it when it is downloaded.
  Future<void> download(BuildContext context, MediaItem album);

  bool canInstantMix(BuildContext context, MediaItem album) => false;

  Future<void> instantMix(BuildContext context, MediaItem album) async {}

  Future<void> discovery(BuildContext context, MediaItem album) async {}

  bool canPin(BuildContext context, MediaItem album) => false;

  Future<void> pin(BuildContext context, MediaItem album) async {}

  /// Null when the album has no artist to go to.
  Future<void> Function()? openArtist(BuildContext context, MediaItem album) => null;

  /// Keith's whole album screen.
  void openClassic(BuildContext context, MediaItem album, {required bool offline});

  /// Wraps [child] with the item menu of [item] (a track or the album); [showMenu] then finds it.
  Widget decorate(BuildContext context, MediaItem item, Widget child) => child;

  void showMenu(BuildContext focusContext) {}

  Widget? artworkFor(MediaItem item) => null;
}

/// The NG album page (`mus-05`): the cover, title and facts on the left with Play, Shuffle, Download and More; the
/// tracks on the right, the playing one marked. OK on a track plays the album from it; Hold OK opens the track's
/// menu. More holds Instant Mix, Music discovery, Pin to Music home, Go to artist, every action of the album's own
/// menu and the classic album view.
class NgAlbumPage extends StatefulWidget {
  const NgAlbumPage({
    super.key,
    required this.source,
    required this.actions,
    this.isOffline = false,
    this.showClock = true,
  });

  final NgAlbumSource source;
  final NgAlbumActions actions;
  final bool isOffline;
  final bool showClock;

  @override
  State<NgAlbumPage> createState() => _NgAlbumPageState();
}

class _NgAlbumPageState extends State<NgAlbumPage> {
  /// A soft shadow under text on the blurred cover wash, so the meta lines never fall to grey on grey.
  static const List<Shadow> _shadow = [Shadow(color: Color(0xB3000000), blurRadius: 6, offset: Offset(0, 1))];

  static const double _left = 48;
  static const double _listLeft = 312;
  static const double _cover = 200;

  final FocusNode _playNode = FocusNode(debugLabel: 'album-play');
  final FocusNode _moreNode = FocusNode(debugLabel: 'album-more');
  final ScrollController _scroll = ScrollController();

  NgAlbumSource get _source => widget.source;
  NgAlbumData get _data => _source.data;

  @override
  void initState() {
    super.initState();
    _source.addListener(_changed);
    unawaited(_source.load());
  }

  @override
  void dispose() {
    _source.removeListener(_changed);
    _playNode.dispose();
    _moreNode.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _more() async {
    final m = t.ng.b11.music;
    final album = _data.album;
    final artist = widget.actions.openArtist(context, album);
    final options = <(String, String)>[
      if (widget.actions.canInstantMix(context, album)) ('mix', t.music.instantMix),
      ('discovery', t.musicExperience.title),
      if (widget.actions.canPin(context, album)) ('pin', t.musicTools.pinToHome),
      if (artist != null) ('artist', t.music.goToArtist),
      ('menu', m.moreActions),
      ('classic', m.classicAlbum),
    ];
    // The standard right-hand sheet, like every other More (the centred dialog was the odd one out).
    final pick = await showNgGroupedMenu<String>(context, title: album.displayTitle, groups: [('', options)]);
    if (!mounted) return;
    switch (pick) {
      case 'mix':
        await widget.actions.instantMix(context, album);
      case 'discovery':
        await widget.actions.discovery(context, album);
      case 'pin':
        await widget.actions.pin(context, album);
      case 'artist':
        await artist!();
      case 'menu':
        widget.actions.showMenu(_moreNode.context ?? context);
      case 'classic':
        widget.actions.openClassic(context, album, offline: widget.isOffline);
    }
    if (mounted && pick != 'artist' && pick != 'classic') _moreNode.requestFocus();
  }

  String _downloadLabel() {
    final m = t.ng.b11.music;
    return switch (_source.download) {
      NgAlbumDownloadState.queueing || NgAlbumDownloadState.queued => m.dlQueued,
      NgAlbumDownloadState.downloading =>
        _source.downloadFraction == null
            ? m.dlDownloading
            : m.dlPercent(percent: (_source.downloadFraction! * 100).round()),
      NgAlbumDownloadState.done => m.dlDone,
      NgAlbumDownloadState.partial => m.dlPartial,
      _ => m.dlDownload,
    };
  }

  String _facts() {
    final m = t.ng.b11.music;
    final d = _data;
    final minutes = (d.totalMs / 60000).round();
    return [
      if ((d.album.albumArtistTitle ?? '').isNotEmpty) d.album.albumArtistTitle!,
      if (d.album.year != null) '${d.album.year}',
      if (d.tracks.isNotEmpty) t.music.trackCount(n: d.tracks.length),
      if (minutes > 0) m.minutes(n: minutes),
    ].join('  ·  ');
  }

  void _reveal(BuildContext rowContext) {
    Scrollable.ensureVisible(
      rowContext,
      alignment: .5,
      duration: NgKit.debugFreezeMotion ? Duration.zero : const Duration(milliseconds: 160),
      curve: NgKit.ease,
    );
  }

  Widget _trackRow(MediaItem track, {required bool first}) {
    final tokens = NgTokens.of(context);
    final m = t.ng.b11.music;
    final playing = _source.playingKey == track.globalKey;
    final accent = tokens.accent;
    final number = Text(
      playing ? '' : '${track.trackNumber ?? ''}',
      style: NgKit.text(14, 20, tokens.textTertiary, weight: FontWeight.w600, tabular: true),
    );
    final artist = track.trackArtistTitle;
    final caption = artist != null && artist.isNotEmpty && artist != _data.album.albumArtistTitle ? artist : null;
    final ms = track.durationMs;
    return widget.actions.decorate(
      context,
      track,
      Builder(
        builder: (rowContext) => NgRow(
          label: track.title ?? '',
          caption: caption,
          autofocus: false,
          leading: SizedBox(
            width: 24,
            child: Center(child: playing ? NgGlyph('vol', size: 16, color: accent) : number),
          ),
          end: NgRowEnd.custom(
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                WatchedCheck(item: track),
                if (playing) ...[
                  Text(m.playing, style: NgKit.text(13, 20, accent, weight: FontWeight.w600)),
                  const SizedBox(width: 16),
                ],
                if (ms != null)
                  Text(
                    _clock(ms),
                    style: NgKit.text(13, 20, tokens.textSecondary, weight: FontWeight.w600, tabular: true),
                  ),
              ],
            ),
          ),
          height: caption == null ? 40 : 48,
          onPressed: () => unawaited(widget.actions.playTrack(rowContext, _data, track)),
          onMenu: () => widget.actions.showMenu(rowContext),
          onFocusChange: (focused) {
            if (focused) _reveal(rowContext);
          },
        ),
      ),
    );
  }

  static String _clock(int ms) {
    final s = (ms / 1000).round();
    final h = s ~/ 3600;
    final mm = (s % 3600) ~/ 60;
    final ss = s % 60;
    return h > 0
        ? '$h:${mm.toString().padLeft(2, '0')}:${ss.toString().padLeft(2, '0')}'
        : '$mm:${ss.toString().padLeft(2, '0')}';
  }

  Widget _tracks() {
    final m = t.ng.b11.music;
    final d = _data;
    if (d.failed) {
      return NgStateBlock(
        icon: 'alert',
        kind: NgStateKind.error,
        title: m.tracksFailed,
        actions: [NgPill(label: t.common.retry, onPressed: () => unawaited(_source.load()))],
      );
    }
    if (d.loading && d.tracks.isEmpty) return NgStateBlock(icon: 'music', title: m.tracksLoading);
    if (d.tracks.isEmpty) return NgStateBlock(icon: 'music', title: m.tracksEmpty);
    final multiDisc = d.tracks.map((x) => x.discNumber ?? 1).toSet().length > 1;
    final rows = <Widget>[];
    int? disc;
    for (final (i, track) in d.tracks.indexed) {
      final n = track.discNumber ?? 1;
      if (multiDisc && n != disc) {
        rows.add(
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 14, bottom: 6, left: 12),
            child: NgGroupLabel(t.music.discNumber(n: n)),
          ),
        );
      }
      disc = n;
      rows.add(_trackRow(track, first: i == 0));
      rows.add(const SizedBox(height: ngRowGap));
    }
    return SingleChildScrollView(
      controller: _scroll,
      clipBehavior: Clip.hardEdge,
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final m = t.ng.b11.music;
    final album = _data.album;
    final hasDownload = _source.download != NgAlbumDownloadState.hidden;
    return NgSurface(
      name: 'music-album',
      child: Material(
        color: tokens.base,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.biggest;
            return FocusTraversalGroup(
              policy: ReadingOrderTraversalPolicy(),
              child: Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  Positioned.fill(
                    child: NgMusicBackdrop(item: album, size: size, artwork: widget.actions.artworkFor(album)),
                  ),
                  Positioned(
                    left: _left,
                    top: 48,
                    width: _cover,
                    height: _cover,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: WatchedArtwork(
                        item: album,
                        child: NgMusicCover(
                          path: album.thumbPath,
                          serverId: album.serverId,
                          size: _cover,
                          glyph: 'music',
                          artwork: widget.actions.artworkFor(album),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: _left,
                    top: 48 + _cover + 14,
                    width: _listLeft - _left - 16,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          album.displayTitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: NgKit.text(26, 30, tokens.textPrimary, weight: FontWeight.w700),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _facts(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: NgKit.text(
                            13,
                            18,
                            tokens.textSecondary,
                            weight: FontWeight.w500,
                          ).copyWith(shadows: _shadow),
                        ),
                        if ((_data.format ?? '').isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            _data.format!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NgKit.text(
                              12,
                              16,
                              tokens.textBody,
                              weight: FontWeight.w500,
                            ).copyWith(shadows: _shadow),
                          ),
                        ],
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            NgPill(
                              label: t.common.play,
                              icon: 'play',
                              focusNode: _playNode,
                              autofocus: true,
                              onPressed: () => unawaited(widget.actions.play(context, _data)),
                            ),
                            const SizedBox(width: 8),
                            NgPill(
                              label: t.common.shuffle,
                              icon: 'shuffle',
                              onPressed: () => unawaited(widget.actions.play(context, _data, shuffle: true)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (hasDownload)
                              NgPill(
                                label: _downloadLabel(),
                                icon: 'download',
                                onPressed: () => unawaited(widget.actions.download(context, album)),
                              ),
                            widget.actions.decorate(
                              context,
                              album,
                              Builder(
                                builder: (pillContext) => NgPill(
                                  label: m.more,
                                  icon: 'more',
                                  focusNode: _moreNode,
                                  onPressed: () => unawaited(_more()),
                                  onLongPress: () => widget.actions.showMenu(pillContext),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Positioned(left: _listLeft, right: tokens.contentRightInset, top: 56, bottom: 40, child: _tracks()),
                  if (widget.showClock) const Positioned(right: 48, top: 27, child: NgClock()),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
