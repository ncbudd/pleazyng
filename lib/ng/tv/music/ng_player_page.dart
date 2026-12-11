import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/lyrics.dart';
import '../../../media/media_item.dart';
import '../../../widgets/overlay_sheet.dart';
import '../../../widgets/system_clock.dart';
import '../../core/music/ng_player_model.dart';
import '../debug/ng_legacy_detector.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_dialogs.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_pressable.dart';
import '../kit/ng_rows.dart';
import '../kit/ng_states.dart';
import '../theme/ng_tokens.dart';
import 'ng_music_parts.dart';

/// What the Now playing page does besides drawing. The app version drives Keith's `MusicPlaybackService` and his
/// screens; tests record the calls.
abstract class NgPlayerActions {
  const NgPlayerActions();

  Future<void> togglePlay();
  Future<void> stop();
  Future<void> previous();
  Future<void> next();
  void toggleShuffle();
  void cycleRepeat();
  Future<void> seekTo(Duration position);
  Future<void> jumpTo(int queueIndex);

  /// Keith's queue sheet (it needs the sheet host the page installs).
  Future<void> openQueue(BuildContext context);
  Future<void> openSpeakers(BuildContext context);

  /// Null when the track has no artist / album to go to.
  Future<void> Function()? openArtist(BuildContext context, MediaItem track) => null;
  Future<void> Function()? openAlbum(BuildContext context, MediaItem track) => null;
  Future<void> discovery(BuildContext context, MediaItem track) async {}
  Future<void> signalPath(BuildContext context) async {}
  Future<void> driving(BuildContext context) async {}
  Future<void> karaoke(BuildContext context, MediaItem track) async {}

  /// The sleep timer: its choice ids are `off`, `15`, `30`, `60`, `end`.
  String sleepCurrent() => 'off';
  void setSleep(String id) {}

  /// A visualizer to draw in place of the cover, or null when this build has none.
  Widget? visualizer(BuildContext context, MediaItem track) => null;

  /// Keith's whole player screen (cast, device groups, mini-player, the jukebox...).
  void openClassic(BuildContext context);

  /// Wraps [child] with the item menu of [track]; [showMenu] then finds it.
  Widget decorate(BuildContext context, MediaItem track, Widget child) => child;
  void showMenu(BuildContext focusContext) {}

  /// A snackbar for [message] (until the NG toast lands).
  void tell(BuildContext context, String message) {}

  Widget? artworkFor(MediaItem track) => null;
}

enum _Mode { art, lyrics, visualizer }

/// The NG Now playing page (`mus-02`) with its lyrics view (`mus-03`): the cover, title, seek bar and transport on
/// the left; up next, Lyrics, Queue, Speakers and More on the right. Lyrics replace the right column and the
/// follow-the-song pill keeps the current line in view. Left and Right on the seek bar move 10 seconds (a held key
/// speeds up); OK on an up-next row jumps to it. Everything Keith's player has is one step away: the queue sheet,
/// speakers, sleep timer, visualizer, sing along, the track menu (like, rating, playlists) and, last in More, his
/// whole player screen.
class NgPlayerPage extends StatefulWidget {
  const NgPlayerPage({super.key, required this.source, required this.actions, this.showClock = true});

  final NgPlayerSource source;
  final NgPlayerActions actions;
  final bool showClock;

  @override
  State<NgPlayerPage> createState() => _NgPlayerPageState();
}

class _NgPlayerPageState extends State<NgPlayerPage> {
  static const double _left = 48;
  static const double _cover = 260;
  static const double _rightLeft = 372;

  final FocusNode _playNode = FocusNode(debugLabel: 'np-play');
  final FocusNode _seekNode = FocusNode(debugLabel: 'np-seek');
  final FocusNode _lyricsNode = FocusNode(debugLabel: 'np-lyrics');
  final FocusNode _moreNode = FocusNode(debugLabel: 'np-more');
  final FocusNode _followNode = FocusNode(debugLabel: 'np-follow');
  final Map<int, FocusNode> _lineNodes = {};
  final ScrollController _lyricScroll = ScrollController();
  StreamSubscription<String>? _errors;

  _Mode _mode = _Mode.art;
  bool _follow = true;
  bool _closing = false;
  bool _focusLines = false;
  bool _firstFrame = true;
  bool _seekFocused = false;
  Duration? _pendingSeek;
  Timer? _seekTimer;
  LogicalKeyboardKey? _seekKey;
  int _repeats = 0;
  int _lastLine = -1;
  String? _lyricsFor;
  Future<Lyrics?>? _lyrics;

  NgPlayerSource get _s => widget.source;

  @override
  void initState() {
    super.initState();
    _s.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) => _firstFrame = false);
    _errors = _s.errorMessages.listen((message) {
      if (mounted) widget.actions.tell(context, message);
    });
  }

  @override
  void dispose() {
    _s.removeListener(_changed);
    _errors?.cancel();
    _seekTimer?.cancel();
    for (final n in [_playNode, _seekNode, _lyricsNode, _moreNode, _followNode, ..._lineNodes.values]) {
      n.dispose();
    }
    _lyricScroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    if (_s.track == null && !_closing) {
      _closing = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _closeForIdle());
    }
    setState(() {});
  }

  /// The session ended elsewhere: leave, without taking another screen on top with us.
  void _closeForIdle() {
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route == null || route.isFirst || !route.isActive) return;
    final navigator = Navigator.of(context);
    if (route.isCurrent) {
      navigator.pop();
    } else {
      navigator.removeRoute(route);
    }
  }

  FocusNode _line(int i) => _lineNodes.putIfAbsent(i, () => FocusNode(debugLabel: 'np-line-$i'));

  // ---- Seek (10 s steps, accelerating while held, flushed after a short pause) ----

  KeyEventResult _seekKeys(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    final left = key == LogicalKeyboardKey.arrowLeft;
    final right = key == LogicalKeyboardKey.arrowRight;
    if (!left && !right) return KeyEventResult.ignored;
    if (event is KeyUpEvent) {
      _flushSeek();
      _repeats = 0;
      _seekKey = null;
      return KeyEventResult.handled;
    }
    final total = _s.duration;
    if (total <= Duration.zero) return KeyEventResult.handled;
    if (_seekKey != key) {
      _seekKey = key;
      _repeats = 0;
    }
    if (event is KeyRepeatEvent) _repeats++;
    final multiplier = event is KeyRepeatEvent ? (1 + _repeats ~/ 6).clamp(1, 6) : 1;
    final step = Duration(seconds: 10 * multiplier);
    final base = _pendingSeek ?? _s.position;
    var target = right ? base + step : base - step;
    if (target < Duration.zero) target = Duration.zero;
    if (target > total) target = total;
    setState(() => _pendingSeek = target);
    _seekTimer?.cancel();
    _seekTimer = Timer(const Duration(milliseconds: 350), _flushSeek);
    return KeyEventResult.handled;
  }

  void _flushSeek() {
    _seekTimer?.cancel();
    final target = _pendingSeek;
    if (target == null) return;
    unawaited(widget.actions.seekTo(target));
    if (mounted) setState(() => _pendingSeek = null);
  }

  // ---- Commands ----

  void _back() {
    if (_mode != _Mode.art) {
      setState(() => _mode = _Mode.art);
      _lyricsNode.requestFocus();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  void _toggleLyrics() {
    setState(() {
      _mode = _mode == _Mode.lyrics ? _Mode.art : _Mode.lyrics;
      _follow = true;
      _lastLine = -1;
      _focusLines = _mode == _Mode.lyrics;
    });
    if (_mode == _Mode.art) WidgetsBinding.instance.addPostFrameCallback((_) => _lyricsNode.requestFocus());
  }

  Future<void> _pickSleep() async {
    final pick = await showNgChoiceDialog<String>(
      context,
      title: t.music.sleepTimer,
      current: widget.actions.sleepCurrent(),
      options: [
        ('off', t.common.off),
        for (final m in const [15, 30, 60]) ('$m', t.music.sleepTimerMinutes(n: m)),
        ('end', t.music.sleepTimerEndOfTrack),
      ],
    );
    if (pick != null) widget.actions.setSleep(pick);
  }

  Future<void> _more() async {
    final m = t.ng.b11.music;
    final track = _s.track;
    if (track == null) return;
    final artist = widget.actions.openArtist(context, track);
    final album = widget.actions.openAlbum(context, track);
    final hasViz = widget.actions.visualizer(context, track) != null;
    final options = <(String, String)>[
      ('menu', m.trackOptions),
      if (artist != null) ('artist', t.music.goToArtist),
      if (album != null) ('album', t.music.goToAlbum),
      ('discovery', t.musicExperience.title),
      if (hasViz) ('viz', t.music.visualizer),
      ('sleep', t.music.sleepTimer),
      ('sing', m.singAlong),
      ('signal', t.musicExperience.signalPath),
      ('driving', t.musicExperience.driving),
      ('stop', t.music.stopPlayback),
      ('classic', m.allPlayerOptions),
    ];
    final pick = await showNgChoiceDialog<String>(context, title: track.displayTitle, options: options);
    if (!mounted) return;
    switch (pick) {
      case 'menu':
        widget.actions.showMenu(_moreNode.context ?? context);
      case 'artist':
        await artist!();
      case 'album':
        await album!();
      case 'discovery':
        await widget.actions.discovery(context, track);
      case 'viz':
        setState(() => _mode = _mode == _Mode.visualizer ? _Mode.art : _Mode.visualizer);
      case 'sleep':
        await _pickSleep();
      case 'sing':
        await widget.actions.karaoke(context, track);
      case 'signal':
        await widget.actions.signalPath(context);
      case 'driving':
        await widget.actions.driving(context);
      case 'stop':
        await widget.actions.stop();
      case 'classic':
        widget.actions.openClassic(context);
    }
    if (mounted && pick != 'classic' && pick != 'stop') _moreNode.requestFocus();
  }

  // ---- Pieces ----

  String _clock(Duration d) {
    final s = d.inSeconds.abs();
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final sec = s % 60;
    return h > 0
        ? '$h:${m.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}'
        : '$m:${sec.toString().padLeft(2, '0')}';
  }

  Widget _seekBar(NgTokens tokens) {
    return Focus(
      focusNode: _seekNode,
      onKeyEvent: _seekKeys,
      onFocusChange: (f) => setState(() => _seekFocused = f),
      child: StreamBuilder<Duration>(
        stream: _s.positions,
        initialData: _s.position,
        builder: (context, snap) {
          final total = _s.duration;
          final pos = _pendingSeek ?? snap.data ?? _s.position;
          final fraction = total > Duration.zero ? (pos.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0) : 0.0;
          final left = total > Duration.zero ? total - pos : Duration.zero;
          return Semantics(
            label: t.videoControls.timelineSlider,
            child: SizedBox(
              width: _cover,
              height: 34,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: 10,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Stack(
                        children: [
                          Container(
                            width: _cover,
                            height: _seekFocused ? 5 : 3,
                            decoration: BoxDecoration(
                              color: tokens.textPrimary.withValues(alpha: .18),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                          Container(
                            width: _cover * fraction,
                            height: _seekFocused ? 5 : 3,
                            decoration: BoxDecoration(color: tokens.accent, borderRadius: BorderRadius.circular(3)),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _clock(pos),
                        style: NgKit.text(12, 16, tokens.textPrimary, weight: FontWeight.w600, tabular: true),
                      ),
                      Text(
                        total > Duration.zero ? '-${_clock(left)}' : '',
                        style: NgKit.text(12, 16, tokens.textPrimary, weight: FontWeight.w600, tabular: true),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _transport() {
    final lyrics = _mode == _Mode.lyrics;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!lyrics) ...[
          NgIconButton(
            key: const ValueKey('np-shuffle'),
            icon: 'shuffle',
            name: t.common.shuffle,
            on: _s.shuffled,
            size: 40,
            onPressed: widget.actions.toggleShuffle,
          ),
          const SizedBox(width: 12),
        ],
        NgIconButton(
          key: const ValueKey('np-prev'),
          icon: 'prev',
          name: t.music.previousTrack,
          size: 40,
          onPressed: () => unawaited(widget.actions.previous()),
        ),
        const SizedBox(width: 12),
        NgIconButton(
          key: const ValueKey('np-play-button'),
          icon: _s.playing ? 'pause' : 'play',
          name: _s.playing ? t.common.pause : t.common.play,
          size: 56,
          focusNode: _playNode,
          autofocus: _firstFrame,
          onPressed: () => unawaited(widget.actions.togglePlay()),
        ),
        const SizedBox(width: 12),
        NgIconButton(
          key: const ValueKey('np-next'),
          icon: 'next',
          name: t.music.nextTrack,
          size: 40,
          onPressed: () => unawaited(widget.actions.next()),
        ),
        if (!lyrics) ...[
          const SizedBox(width: 12),
          NgIconButton(
            key: const ValueKey('np-repeat'),
            icon: 'repeat',
            name: switch (_s.repeat) {
              NgRepeat.off => t.music.repeat,
              NgRepeat.all => t.music.repeatAll,
              NgRepeat.one => t.music.repeatOne,
            },
            on: _s.repeat != NgRepeat.off,
            size: 40,
            onPressed: widget.actions.cycleRepeat,
          ),
        ],
      ],
    );
  }

  Widget _upNext(NgTokens tokens) {
    final m = t.ng.b11.music;
    final from = _s.fromTitle;
    final rows = _s.upNext;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          from == null ? m.upNext : m.upNextFrom(title: from),
          style: NgKit.text(13, 18, tokens.textSecondary, weight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Text(m.queueEnds, style: NgKit.text(13, 18, tokens.textTertiary, weight: FontWeight.w500)),
          )
        else
          for (final e in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: NgRow(
                label: e.track.displayTitle,
                caption: [
                  if ((e.track.trackArtistTitle ?? '').isNotEmpty) e.track.trackArtistTitle!,
                  if ((e.track.albumTitle ?? '').isNotEmpty) e.track.albumTitle!,
                ].join('  ·  '),
                height: 54,
                leading: SizedBox.square(
                  dimension: 40,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: NgMusicCover(
                      path: e.track.thumbPath ?? e.track.parentThumbPath,
                      serverId: e.track.serverId,
                      size: 40,
                      artwork: widget.actions.artworkFor(e.track),
                    ),
                  ),
                ),
                end: NgRowEnd.custom(
                  Text(
                    e.track.durationMs == null ? '' : _clock(Duration(milliseconds: e.track.durationMs!)),
                    style: NgKit.text(13, 18, tokens.textSecondary, weight: FontWeight.w600, tabular: true),
                  ),
                ),
                onPressed: () => unawaited(widget.actions.jumpTo(e.index)),
              ),
            ),
      ],
    );
  }

  Widget _buttons() {
    final m = t.ng.b11.music;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        NgPill(label: t.music.lyrics, icon: 'lyrics', focusNode: _lyricsNode, onPressed: _toggleLyrics),
        NgPill(label: t.music.queue, icon: 'queue', onPressed: () => unawaited(widget.actions.openQueue(context))),
        NgPill(label: m.speakers, icon: 'cast', onPressed: () => unawaited(widget.actions.openSpeakers(context))),
        widget.actions.decorate(
          context,
          _s.track!,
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
    );
  }

  // ---- Lyrics ----

  Widget _lyricsPane(NgTokens tokens, MediaItem track) {
    final m = t.ng.b11.music;
    if (_lyricsFor != track.globalKey) {
      _lyricsFor = track.globalKey;
      _lyrics = _s.lyricsFor(track);
      _lastLine = -1;
    }
    return FutureBuilder<Lyrics?>(
      future: _lyrics,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return NgStateBlock(icon: 'lyrics', title: m.lyricsLoading);
        }
        final lyrics = snap.data;
        if (snap.hasError || lyrics == null || lyrics.isEmpty) {
          return NgStateBlock(icon: 'lyrics', title: t.music.noLyrics);
        }
        return StreamBuilder<Duration>(
          stream: _s.positions,
          initialData: _s.position,
          builder: (context, pos) {
            final now = (pos.data ?? Duration.zero).inMilliseconds;
            var active = -1;
            if (lyrics.synced) {
              for (var i = 0; i < lyrics.lines.length; i++) {
                final start = lyrics.lines[i].startMs;
                if (start != null && start <= now) active = i;
              }
            }
            if (_focusLines) {
              _focusLines = false;
              final first = active < 0 ? 0 : active;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && _mode == _Mode.lyrics) _line(first).requestFocus();
              });
            }
            if (_follow && active >= 0 && active != _lastLine) {
              _lastLine = active;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                final ctx = _line(active).context;
                if (!mounted || ctx == null || !_follow) return;
                Scrollable.ensureVisible(
                  ctx,
                  alignment: .45,
                  duration: NgKit.debugFreezeMotion ? Duration.zero : const Duration(milliseconds: 280),
                  curve: NgKit.ease,
                );
              });
            }
            return ListView.builder(
              controller: _lyricScroll,
              clipBehavior: Clip.hardEdge,
              padding: const EdgeInsets.symmetric(vertical: 120),
              itemCount: lyrics.lines.length,
              itemBuilder: (context, i) {
                final line = lyrics.lines[i];
                final isActive = i == active;
                final text = line.text.trim().isEmpty ? '·' : line.text;
                return NgPressable(
                  focusNode: _line(i),
                  autofocus: i == (active < 0 ? 0 : active) && _mode == _Mode.lyrics,
                  onFocusChange: (f) {
                    if (f && _follow && i != active && active >= 0) setState(() => _follow = false);
                  },
                  onPressed: lyrics.synced && line.startMs != null
                      ? () => unawaited(widget.actions.seekTo(Duration(milliseconds: line.startMs!)))
                      : null,
                  semanticLabel: text,
                  builder: (context, state) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 8),
                    child: Text(
                      text,
                      style: NgKit.text(
                        isActive ? 28 : 22,
                        isActive ? 34 : 28,
                        isActive || state.focused
                            ? tokens.textPrimary
                            : tokens.textPrimary.withValues(alpha: lyrics.synced ? .45 : .8),
                        weight: isActive ? FontWeight.w700 : FontWeight.w600,
                      ),
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final m = t.ng.b11.music;
    final track = _s.track;
    if (track == null) return Material(color: tokens.base, child: const SizedBox.expand());
    final lyrics = _mode == _Mode.lyrics;
    final artist = track.trackArtistTitle;
    final line = [
      if ((artist ?? '').isNotEmpty) artist!,
      if ((track.albumTitle ?? '').isNotEmpty) track.albumTitle!,
      if (track.albumYear != null) '${track.albumYear}',
    ].join('  ·  ');
    final signal = _s.signalLine;
    final cover = track.thumbPath ?? track.parentThumbPath;
    final viz = _mode == _Mode.visualizer ? widget.actions.visualizer(context, track) : null;
    return NgSurface(
      name: 'music-player',
      child: OverlaySheetHost(
        canPop: _mode == _Mode.art,
        onBack: _back,
        child: Material(
          color: tokens.base,
          child: LayoutBuilder(
            builder: (context, c) => FocusTraversalGroup(
              policy: ReadingOrderTraversalPolicy(),
              child: Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  Positioned.fill(
                    child: NgMusicBackdrop(
                      item: track,
                      path: cover,
                      size: c.biggest,
                      artwork: widget.actions.artworkFor(track),
                    ),
                  ),
                  Positioned(
                    left: _left,
                    top: 70,
                    width: _cover,
                    height: _cover,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child:
                          viz ??
                          NgMusicCover(
                            path: cover,
                            serverId: track.serverId,
                            size: _cover,
                            artwork: widget.actions.artworkFor(track),
                          ),
                    ),
                  ),
                  Positioned(
                    left: _left,
                    top: 346,
                    width: _cover + 40,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          track.displayTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NgKit.text(22, 28, tokens.textPrimary, weight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          line,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NgKit.text(13, 18, tokens.textBody, weight: FontWeight.w500),
                        ),
                      ],
                    ),
                  ),
                  Positioned(left: _left, top: 412, child: _seekBar(tokens)),
                  Positioned(left: _left, top: 456, child: _transport()),
                  if (lyrics)
                    Positioned(
                      left: _rightLeft + 12,
                      right: tokens.contentRightInset + 24,
                      top: 36,
                      bottom: 70,
                      child: _lyricsPane(tokens, track),
                    )
                  else
                    Positioned(
                      left: _rightLeft,
                      right: tokens.contentRightInset + 24,
                      top: 70,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _upNext(tokens),
                          const SizedBox(height: 14),
                          _buttons(),
                          if (signal != null) ...[
                            const SizedBox(height: 14),
                            Text(signal, style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w500)),
                          ],
                        ],
                      ),
                    ),
                  if (lyrics)
                    Positioned(
                      right: tokens.contentRightInset + 70,
                      top: 24,
                      child: NgPill(
                        label: m.followSong,
                        icon: _follow ? 'check' : null,
                        focusNode: _followNode,
                        onPressed: () => setState(() {
                          _follow = true;
                          _lastLine = -1;
                        }),
                      ),
                    ),
                  if (widget.showClock)
                    Positioned(
                      right: tokens.contentRightInset,
                      top: 27,
                      child: SystemClock(
                        style: tokens
                            .text(13, 18, tokens.textPrimary, weight: FontWeight.w600)
                            .copyWith(
                              shadows: const [Shadow(color: Color(0xBF000000), blurRadius: 8, offset: Offset(0, 1))],
                            ),
                      ),
                    ),
                  if (lyrics)
                    Positioned(
                      left: _rightLeft + 12,
                      bottom: 14,
                      child: IgnorePointer(
                        child: NgKeyHints([
                          (m.hintLineKeys, m.hintLine),
                          ('OK', m.hintPlayLine),
                          (t.common.back, m.hintBackNow),
                        ]),
                      ),
                    )
                  else
                    Positioned(
                      left: _left,
                      bottom: 14,
                      child: IgnorePointer(child: NgKeyHints([('OK', m.hintPlayPause)])),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
