import 'ng_more_panel.dart' show ngItemMenuPresenter;
import '../../../providers/watch_state_store.dart';
import '../../../widgets/watched_indicator.dart';
import '../music/ng_music_playlist_page.dart';
import 'dart:async';

import 'package:flutter/material.dart' show MaterialPageRoute;
import 'package:flutter/widgets.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../media/media_playlist.dart';
import '../../../screens/collection_detail_screen.dart';
import '../../../screens/playlist/playlist_detail_screen.dart';
import '../../../utils/media_navigation_helper.dart';
import '../../../widgets/media_context_menu.dart';
import '../../core/detail/ng_list_app_source.dart';
import '../../core/detail/ng_list_controller.dart';
import '../../core/media/ng_duration.dart';
import '../focus/ng_focus_key.dart';
import '../focus/ng_focus_target.dart';
import '../home/ng_captions.dart';
import '../home/ng_home_cards.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_rows.dart';
import '../onboarding/ng_onb_page.dart';
import '../parts/ng_art.dart';
import '../theme/ng_tokens.dart';
import '../widgets/ng_surfaces.dart';
import '../../core/media/ng_format.dart';
import '../debug/ng_legacy_detector.dart';
import 'ng_detail_backdrop.dart';
import 'ng_detail_parts.dart';
import 'ng_movie_page.dart';
import '../kit/ng_look_ahead.dart';

/// What a collection or playlist page does to the app; tests replace it.
abstract interface class NgListActions {
  /// Opens a title of the list.
  void openItem(BuildContext context, MediaItem item);

  /// The existing full screen of the list (downloads, sync rules, edit, delete, reorder, remove), over this page.
  Future<bool> openClassic(BuildContext context, NgListSubject subject);

  /// Wraps a list row so the title's own menu (remove from collection and the rest) opens on Hold OK.
  Widget decorate(BuildContext context, MediaItem item, Widget child);

  /// Opens the menu of the [decorate]d row [focusContext] is in.
  void showMenu(BuildContext focusContext);
}

class AppListActions implements NgListActions {
  const AppListActions();

  @override
  void openItem(BuildContext context, MediaItem item) => unawaited(navigateToMediaItem(context, item));

  @override
  Future<bool> openClassic(BuildContext context, NgListSubject subject) async {
    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => NgLegacy(
          name: subject.isPlaylist ? 'PlaylistDetailScreen' : 'CollectionDetailScreen',
          child: subject.isPlaylist
              ? PlaylistDetailScreen(playlist: subject.playlist!)
              : CollectionDetailScreen(collection: subject.collection!),
        ),
      ),
    );
    return result == true;
  }

  @override
  Widget decorate(BuildContext context, MediaItem item, Widget child) =>
      MediaContextMenu(item: item, presenter: ngItemMenuPresenter(item), child: child);

  @override
  void showMenu(BuildContext focusContext) =>
      focusContext.findAncestorStateOfType<MediaContextMenuState>()?.showContextMenu(focusContext);
}

/// The route for a collection (det-04) or a playlist (det-05).
PageRoute<bool> ngListRoute(NgListSubject subject, {NgListSource? source, NgListActions? actions}) =>
    PageRouteBuilder<bool>(
      opaque: true,
      settings: RouteSettings(name: subject.isPlaylist ? 'ng-playlist' : 'ng-collection'),
      pageBuilder: (_, _, _) =>
          NgListPage(subject: subject, source: source, actions: actions ?? const AppListActions()),
      transitionsBuilder: (_, animation, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic),
        child: child,
      ),
      transitionDuration: const Duration(milliseconds: 300),
      reverseTransitionDuration: const Duration(milliseconds: 300),
    );

/// The route builders the hooks install: a collection (a [MediaItem] of kind collection), a playlist record.
PageRoute<bool>? buildNgCollectionRoute(MediaItem collection) => ngListRoute(NgListSubject.collection(collection));

/// Video playlists only: music and photo playlists keep the music and photo screens' own page (their queue and
/// viewer behaviour live there).
PageRoute<bool>? buildNgPlaylistRoute(MediaPlaylist playlist) {
  if (playlist.playlistType == 'video') return ngListRoute(NgListSubject.playlist(playlist));
  if (playlist.playlistType == 'audio') {
    return PageRouteBuilder<bool>(
      opaque: true,
      settings: const RouteSettings(name: 'ng-music-playlist'),
      pageBuilder: (_, _, _) => NgMusicPlaylistPage(playlist: playlist),
      transitionsBuilder: (_, animation, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
        child: child,
      ),
      transitionDuration: const Duration(milliseconds: 260),
      reverseTransitionDuration: const Duration(milliseconds: 220),
    );
  }
  return null;
}

/// Strings of these pages: ng.s3c.list in the i18n files.
abstract final class NgListStrings {
  static String get collection => t.ng.s3c.list.collection;
  static String get playlist => t.ng.s3c.list.playlist;
  static String titles(int n) => t.ng.s3c.list.titles(n: n);
  static String songs(int n) => t.ng.s3c.list.songs(n: n);
  static String unwatched(int n) => t.ng.s3c.list.unwatched(n: n);
  static String years(int from, int to) => from == to ? '$from' : t.ng.s3c.list.years(from: from, to: to);
  static String get playInOrder => t.ng.s3c.list.playInOrder;
  static String firstUnwatched(int n) => t.ng.s3c.list.firstUnwatched(n: n);
  static String get startsWithFirst => t.ng.s3c.list.startsWithFirst;
  static String get play => t.ng.s3c.list.play;
  static String get shuffle => t.ng.s3c.list.shuffle;
  static String get more => t.ng.s3c.list.more;
  static String get watched => t.ng.s3c.list.watched;
  static String get empty => t.ng.s3c.list.empty;
  static String get loadFailed => t.ng.s3c.list.loadFailed;
  static String get moreTitle => t.ng.s3c.list.moreTitle;
  static String get openClassic => t.ng.s3c.list.openClassic;
  static String get openClassicCaption => t.ng.s3c.list.openClassicCaption;
  static String get keyOk => t.ng.s3c.list.keyOk;
  static String get hintPlaysFromHere => t.ng.s3c.list.hintPlaysFromHere;
  static String get keyRight => t.ng.s3c.list.keyRight;
  static String get hintMenu => t.ng.s3c.list.hintMenu;
}

/// "3:42", "1:02:10".
String ngTrackLength(int? ms) {
  if (ms == null || ms <= 0) return '';
  final total = (ms / 1000).round();
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
}

/// The collection and playlist page: owns the controller and loads it, then draws the collection (det-04: the
/// art, title, facts, Play in order, Shuffle, More and a row of posters) or the playlist (det-05: the cover and
/// actions on the left, the entries as rows on the right). Pops with whether the list changed (it never does
/// here; the full screen behind More reports a deleted collection).
class NgListPage extends StatefulWidget {
  const NgListPage({super.key, required this.subject, this.source, this.actions = const AppListActions()});

  final NgListSubject subject;

  /// Replaces the app's media client (tests); null reads it from the context.
  final NgListSource? source;
  final NgListActions actions;

  @override
  State<NgListPage> createState() => _NgListPageState();
}

class _NgListPageState extends State<NgListPage> {
  NgListController? _controller;
  bool _changed = false;
  final FocusNode _playNode = FocusNode(debugLabel: 'ng-list-play');

  NgListController get _c => _controller!;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller != null) return;
    _controller = NgListController(subject: widget.subject, source: widget.source ?? AppListSource(context));
    _controller!.addListener(_focusPlayOnce);
    unawaited(_controller!.load());
  }

  bool _focused = false;

  /// Play is disabled until the list has loaded, so it takes the first focus once it has (an autofocus would have
  /// been spent on the disabled tile).
  void _focusPlayOnce() {
    if (_focused || _c.isLoading || (!_c.failed && _c.items.isEmpty)) return;
    _focused = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _playNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _controller?.dispose();
    _playNode.dispose();
    super.dispose();
  }

  void _playOrRetry() {
    if (_c.failed) {
      unawaited(_c.load());
    } else {
      _play(shuffle: false);
    }
  }

  void _play({required bool shuffle, MediaItem? start}) async {
    try {
      await _c.source.play(widget.subject, shuffle: shuffle, start: start);
    } catch (_) {
      if (mounted) await _c.load();
    }
  }

  Future<void> _more(BuildContext context) async {
    await showNgOverlay<void>(
      context,
      name: 'ng-list-more',
      dim: NgKit.sheetDim,
      motion: NgOverlayMotion.fromRight,
      builder: (_) => NgSheetFrame(
        title: NgListStrings.moreTitle,
        subtitle: widget.subject.title,
        child: Builder(
          builder: (sheet) => NgSheetList(
            children: [
              NgRow(
                key: const ValueKey('ng-list-more-classic'),
                label: NgListStrings.openClassic,
                caption: NgListStrings.openClassicCaption,
                icon: 'wrench',
                autofocus: true,
                end: NgRowEnd.chevron(),
                onPressed: () {
                  Navigator.of(sheet).pop();
                  unawaited(_openClassic(context));
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openClassic(BuildContext context) async {
    final changed = await widget.actions.openClassic(context, widget.subject);
    if (!mounted) return;
    if (changed) {
      _changed = true;
      // A deleted or emptied list: reload; the page leaves when the list is gone.
      Navigator.of(this.context).pop(true);
    } else {
      unawaited(_c.load());
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<bool>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        Navigator.of(context).pop(_changed);
      },
      child: NgSurface(
        name: widget.subject.isPlaylist ? 'detail-playlist' : 'detail-collection',
        child: ListenableBuilder(
          listenable: _c,
          builder: (context, _) => widget.subject.isPlaylist ? _playlist(context) : _collection(context),
        ),
      ),
    );
  }

  // --- det-04: a collection ------------------------------------------------------------------------------

  String _collectionFacts() {
    final parts = <String>[
      NgListStrings.collection,
      if (_c.count > 0) NgListStrings.titles(_c.count),
      if (!_c.hasMore)
        if (_c.years case final y?) NgListStrings.years(y.from, y.to),
      if (!_c.hasMore && !_c.isLoading && _c.items.isNotEmpty && _c.unwatched > 0)
        NgListStrings.unwatched(_c.unwatched),
    ];
    return parts.join(' · ');
  }

  /// The collection's own art, when it has any.
  bool get _usesOwnArt {
    final art = widget.subject.collection?.artPath;
    return art != null && art.isNotEmpty;
  }

  /// The item whose art fills the page: the collection's own, else the first item that has art (the featured one).
  MediaItem? _backdropItem() {
    if (_usesOwnArt) return widget.subject.collection;
    for (final item in _c.items) {
      final art = item.artPath;
      if (art != null && art.isNotEmpty) return item;
    }
    return null;
  }

  /// A collection without art of its own: the first title's art, blurred and darkened so it reads as a mood, not a
  /// picture (K1).
  Widget _fallbackBackdrop(MediaItem item, Size size) => NgDetailBackdrop(item: item, size: size, blurArt: true);

  Widget _collection(BuildContext context) {
    final tokens = NgTokens.of(context);
    final s = widget.subject;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final titleStyle = NgKit.text(
          46,
          48,
          tokens.textPrimary,
          weight: FontWeight.w700,
        ).copyWith(letterSpacing: -0.46);
        final first = _c.firstUnwatchedIndex;
        final hasSummary = s.summary != null && s.summary!.trim().isNotEmpty;
        // N2: with no summary the action row sits 20 dp under the facts line and the body follows it up.
        final lift = hasSummary ? 0.0 : 42.0;
        final ready = !_c.isLoading && _c.items.isNotEmpty;
        final width = size.width - NgMovieLayout.left - NgMovieLayout.right;
        return ColoredBox(
          color: tokens.base,
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              if (_backdropItem() case final art?)
                Positioned.fill(
                  child: _usesOwnArt ? NgDetailBackdrop(item: art, size: size) : _fallbackBackdrop(art, size),
                ),
              Positioned(
                left: NgMovieLayout.left,
                top: 0,
                height: NgMovieLayout.logoBottom,
                width: width < NgMovieLayout.titleWidth * 1.6 ? width : NgMovieLayout.titleWidth * 1.6,
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: Text(
                    ngTitleLines(s.title, titleStyle, NgMovieLayout.titleWidth * 1.6),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: titleStyle,
                  ),
                ),
              ),
              Positioned(
                left: NgMovieLayout.left,
                top: NgMovieLayout.metaTop,
                width: width,
                child: NgFactsLine(_collectionFacts().split(' · ')),
              ),
              if (hasSummary)
                Positioned(
                  left: NgMovieLayout.left,
                  top: NgMovieLayout.synopsisTop,
                  width: NgMovieLayout.synopsisWidth,
                  child: Text(
                    s.summary!.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: NgKit.text(14, 20, tokens.textBody),
                  ),
                ),
              Positioned(
                left: NgMovieLayout.controlLeft,
                top: 196 - lift,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    NgPlayTile(
                      key: const ValueKey('ng-list-play'),
                      title: _c.failed ? t.common.retry : NgListStrings.playInOrder,
                      subtitle: _c.failed
                          ? (s.serverName ?? s.serverId ?? s.title)
                          : first == null || first == 0
                          ? NgListStrings.startsWithFirst
                          : NgListStrings.firstUnwatched(first + 1),
                      focusNode: _playNode,
                      autofocus: true,
                      underlay: ngDetailUnderlay,
                      roomy: true,
                      enabled: ready || _c.failed,
                      onPressed: _playOrRetry,
                    ),
                    const SizedBox(width: ngDetailPillGap),
                    NgPill(
                      key: const ValueKey('ng-list-shuffle'),
                      label: NgListStrings.shuffle,
                      icon: 'shuffle',
                      underlay: ngDetailUnderlay,
                      enabled: ready,
                      onPressed: () => _play(shuffle: true),
                    ),
                    const SizedBox(width: ngDetailPillGap),
                    Builder(
                      builder: (pill) => NgPill(
                        key: const ValueKey('ng-list-more'),
                        label: NgListStrings.more,
                        icon: 'more',
                        underlay: ngDetailUnderlay,
                        onPressed: () => unawaited(_more(pill)),
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                left: 0,
                top: 272 - lift,
                width: size.width,
                height: size.height - 272 + lift,
                child: _collectionBody(context),
              ),
              const Positioned(right: NgMovieLayout.right, top: 27, child: NgClock()),
            ],
          ),
        );
      },
    );
  }

  Widget _collectionBody(BuildContext context) {
    final tokens = NgTokens.of(context);
    if (_c.isLoading) return const SizedBox.shrink();
    if (_c.failed || _c.items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(left: NgMovieLayout.left),
        child: Text(
          _c.failed ? NgListStrings.loadFailed : NgListStrings.empty,
          style: NgKit.text(14, 20, tokens.textSecondary),
        ),
      );
    }
    final items = _c.items;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      child: NgLookAhead(
        child: ListView.separated(
          key: const ValueKey('ng-list-posters'),
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          padding: const EdgeInsets.only(left: NgMovieLayout.left, right: NgMovieLayout.right),
          itemCount: items.length + (_c.hasMore ? 1 : 0),
          separatorBuilder: (_, _) => SizedBox(width: tokens.cardGap),
          itemBuilder: (context, i) => i == items.length
              ? _nextPage()
              : widget.actions.decorate(
                  context,
                  items[i],
                  Builder(
                    builder: (cell) => NgListPoster(
                      item: items[i],
                      onFocused: () => _approaching(i),
                      onOpen: () => widget.actions.openItem(context, items[i]),
                      onMenu: () => widget.actions.showMenu(cell),
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  // --- det-05: a playlist ------------------------------------------------------------------------------------

  Widget _cover(NgTokens tokens, double side) {
    final s = widget.subject;
    // The server's own composite or poster when it has one; otherwise a mosaic of the first entries' art.
    if (s.posterPath != null && s.posterPath!.isNotEmpty) {
      return NgArt(path: s.posterPath, serverId: s.serverId, width: side, height: side, radius: 10);
    }
    final art = [for (final i in _c.items.take(4)) i];
    if (art.isEmpty) {
      return SizedBox.square(
        dimension: side,
        child: ColoredBox(color: tokens.placeholder),
      );
    }
    final half = side / 2;
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox.square(
        dimension: side,
        child: Wrap(
          children: [
            for (var i = 0; i < 4; i++)
              i < art.length
                  ? NgArt.poster(art[i], width: half, height: half, radius: 0)
                  : SizedBox.square(
                      dimension: half,
                      child: ColoredBox(color: tokens.placeholder),
                    ),
          ],
        ),
      ),
    );
  }

  String _playlistFacts() {
    final audio = widget.subject.playlist?.playlistType == 'audio';
    final n = _c.count;
    return [
      NgListStrings.playlist,
      if (n > 0) audio ? NgListStrings.songs(n) : NgListStrings.titles(n),
      if (ngRuntime(_c.totalDurationMs).isNotEmpty) ngRuntime(_c.totalDurationMs),
    ].join(' · ');
  }

  Widget _playlist(BuildContext context) {
    final tokens = NgTokens.of(context);
    final s = widget.subject;
    final ready = !_c.isLoading && _c.items.isNotEmpty;
    const left = NgMovieLayout.left;
    const cover = 184.0;
    const listLeft = 270.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        return ColoredBox(
          color: tokens.base,
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned(left: left, top: 40, child: _cover(tokens, cover)),
              Positioned(
                left: left,
                top: 236,
                width: listLeft - left - 16,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: NgKit.text(24, 28, tokens.textPrimary, weight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _playlistFacts(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: NgKit.text(13, 18, tokens.textSecondary, weight: FontWeight.w500),
                    ),
                  ],
                ),
              ),
              Positioned(
                left: left,
                top: 332,
                child: FocusTraversalGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      NgPill(
                        key: const ValueKey('ng-list-play'),
                        label: _c.failed ? t.common.retry : NgListStrings.play,
                        icon: _c.failed ? 'refresh' : 'play',
                        focusNode: _playNode,
                        autofocus: true,
                        enabled: ready || _c.failed,
                        onPressed: _playOrRetry,
                      ),
                      const SizedBox(height: 8),
                      NgPill(
                        key: const ValueKey('ng-list-shuffle'),
                        label: NgListStrings.shuffle,
                        icon: 'shuffle',
                        enabled: ready,
                        onPressed: () => _play(shuffle: true),
                      ),
                      const SizedBox(height: 8),
                      Builder(
                        builder: (pill) => NgPill(
                          key: const ValueKey('ng-list-more'),
                          label: NgListStrings.more,
                          icon: 'more',
                          onPressed: () => unawaited(_more(pill)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                left: listLeft,
                top: 44,
                right: NgMovieLayout.right + 16,
                bottom: 56,
                child: _playlistRows(context),
              ),
              Positioned(
                left: listLeft,
                bottom: 20,
                child: NgKeyHints([
                  (NgListStrings.keyOk, NgListStrings.hintPlaysFromHere),
                  (NgListStrings.keyRight, NgListStrings.hintMenu),
                ]),
              ),
              Positioned(right: NgMovieLayout.right, top: 27, child: const NgClock()),
              SizedBox(width: size.width, height: 0),
            ],
          ),
        );
      },
    );
  }

  void _approaching(int index) {
    if (index + 12 >= _c.items.length) unawaited(_c.loadMore());
  }

  Widget _nextPage() => Align(
    alignment: Alignment.centerLeft,
    child: NgPill(
      label: _c.moreFailed ? t.common.retry : t.fileSources.loadMore,
      onPressed: () => unawaited(_c.loadMore(retry: true)),
    ),
  );

  Widget _playlistRows(BuildContext context) {
    final tokens = NgTokens.of(context);
    if (_c.isLoading) return const SizedBox.shrink();
    if (_c.failed || _c.items.isEmpty) {
      return Text(
        _c.failed ? NgListStrings.loadFailed : NgListStrings.empty,
        style: NgKit.text(14, 20, tokens.textSecondary),
      );
    }
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      child: NgSheetList(
        key: const ValueKey('ng-list-rows'),
        fadeColor: tokens.base,
        children: [
          for (final (index, item) in _c.items.indexed)
            widget.actions.decorate(
              context,
              item,
              Builder(
                builder: (cell) => NgRow(
                  key: ValueKey('ng-list-row-${item.globalKey}-$index'),
                  onFocusChange: (focused) {
                    if (focused) _approaching(index);
                  },
                  label: item.displayTitle,
                  caption: _subtitle(item),
                  leading: WatchedArtwork(item: item, child: NgArt.poster(item, width: 40, height: 40, radius: 6)),
                  end: NgRowEnd.custom(
                    Text(
                      ngTrackLength(item.durationMs),
                      style: NgKit.text(14, 18, tokens.textSecondary, weight: FontWeight.w500),
                    ),
                  ),
                  onPressed: () => _play(shuffle: false, start: item),
                  onMenu: () => widget.actions.showMenu(cell),
                ),
              ),
            ),
          if (_c.hasMore) _nextPage(),
        ],
      ),
    );
  }

  /// "Artist · Album" for a song, "Show · S1 E2" for an episode, the year for a film.
  String? _subtitle(MediaItem item) {
    final parts = <String>[
      if (item.grandparentTitle != null && item.grandparentTitle!.isNotEmpty) item.grandparentTitle!,
      if (item.parentTitle != null && item.parentTitle!.isNotEmpty) item.parentTitle!,
      if (item.grandparentTitle == null && item.parentTitle == null && item.year != null) '${item.year}',
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }
}

/// A poster of the collection page (det-04): 110 x 165 with the quality badges (4K, 3D) on the art and a caption
/// that is always there, the title and "year · Watched". Select opens the title, the menu key its menu.
class NgListPoster extends StatefulWidget {
  const NgListPoster({super.key, required this.item, required this.onOpen, this.onMenu, this.onFocused});
  final VoidCallback? onFocused;

  final MediaItem item;
  final VoidCallback onOpen;
  final VoidCallback? onMenu;

  static const Size size = Size(110, 165);

  /// Under the art: 8, the title line (18), the year line (18).
  static const double captionHeight = 46;

  @override
  State<NgListPoster> createState() => _NgListPosterState();
}

class _NgListPosterState extends State<NgListPoster> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final item = context.withFreshWatchState(widget.item);
    final badges = NgCaptions.badges(NgTitleFormat.of(item));
    final progress = NgCaptions.progress(item);
    return NgFocusTarget(
      focusKey: NgFocusKey('list/item:${item.globalKey}'),
      onFocusChange: (focused) {
        setState(() => _focused = focused);
        if (focused) widget.onFocused?.call();
      },
      onKeyEvent: (node, event) => ngHandleCardKey(event, (key) {
        if (key == NgCardKey.select) {
          widget.onOpen();
          return true;
        }
        if (key == NgCardKey.menu && widget.onMenu != null) {
          widget.onMenu!();
          return true;
        }
        return false;
      }),
      child: GestureDetector(
        onTap: widget.onOpen,
        onLongPress: widget.onMenu,
        child: SizedBox(
          width: NgListPoster.size.width,
          height: NgListPoster.size.height + NgListPoster.captionHeight,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              NgCardFrame(
                size: NgListPoster.size,
                radius: tokens.posterRadius,
                focused: _focused,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    NgArt.poster(item, width: NgListPoster.size.width, height: NgListPoster.size.height, radius: 0),
                    WatchedIndicator.compact(item: item),
                    if (progress != null)
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: NgProgressBar(fraction: progress),
                      ),
                    if (badges.isNotEmpty)
                      Positioned(
                        right: 5,
                        bottom: progress != null ? 18 : 5,
                        child: NgQualityBadges(labels: badges),
                      ),
                  ],
                ),
              ),
              Positioned(
                left: 0,
                top: NgListPoster.size.height + 8 + (_focused ? NgListPoster.size.height * 0.04 : 0),
                width: NgListPoster.size.width,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.displayTitle,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: NgKit.text(
                        14,
                        18,
                        _focused ? tokens.textPrimary : tokens.textBody,
                        weight: FontWeight.w600,
                      ),
                    ),
                    WatchedStatus(
                      item: item,
                      builder: (watched) {
                        final sub = [?NgCaptions.year(item), if (watched) NgListStrings.watched].join(' · ');
                        if (sub.isEmpty) return const SizedBox.shrink();
                        return Text(
                          sub,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: NgKit.text(13, 18, tokens.textSecondary, weight: FontWeight.w500),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
