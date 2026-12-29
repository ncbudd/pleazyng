import 'dart:async';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/canonical_video_identity.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../screens/sources/canonical_library_navigation.dart';
import '../../../screens/sources/source_widgets.dart' show SourceCover;
import '../../../screens/sources/sources_screen.dart';
import '../../../sources/publication_library.dart';
import '../../../sources/publication_shelf.dart';
import '../../../sources/source_controller.dart';
import '../../../sources/source_models.dart';
import '../../../utils/app_logger.dart';
import '../../core/home/home_row.dart';
import 'ng_home_actions.dart';

/// The "Cloud files" row of Home (parity 2.20, Keith's `RemoteCloudHomeRail`): the newest videos of the connected
/// cloud sources, read from the local source index only (never a provider request while Home builds). The row is
/// there only when a cloud source has videos that no server row on Home already shows, and it sits under Keep
/// watching. OK opens the file the way Keith's rail does (canonical entry); View all opens the cloud video shelf.
///
/// The cards are the Home cards: each file is a stand-in [MediaItem] (id `cloud:...`) and [NgCloudHomeActions] gives
/// it the cover and the open action, so the band, the hero and the focus code need no special case.
class NgCloudFeed extends ChangeNotifier {
  NgCloudFeed(this._sources) : onOpen = null {
    _sources?.addListener(_onSources);
    _schedule(const Duration(milliseconds: 1));
  }

  /// A feed with [entries] already loaded and no source index (tests); [onOpen] stands in for opening a file.
  @visibleForTesting
  NgCloudFeed.withEntries(List<SourceEntry> entries, {this.onOpen, List<PublicationProgress> progress = const []})
    : _sources = null,
      _entries = entries,
      _watched = finishedPublicationKeys(progress, mode: PublicationMode.watching);

  /// The id of the row.
  static const rowId = 'cloud-files';

  /// Id prefix of the stand-in items.
  static const itemPrefix = 'cloud:';

  final SourceController? _sources;

  /// Stands in for opening a file (tests); null in the app.
  final void Function(BuildContext context, SourceEntry entry)? onOpen;
  Timer? _debounce;
  List<SourceEntry> _entries = const [];
  Set<String> _watched = const {};
  String? _profile;
  int _request = 0;
  bool _disposed = false;

  /// The files loaded, newest first (before the Home de-duplication).
  List<SourceEntry> get entries => _entries;

  @override
  void dispose() {
    _disposed = true;
    _request++;
    _debounce?.cancel();
    _sources?.removeListener(_onSources);
    super.dispose();
  }

  void _onSources() => _schedule(const Duration(milliseconds: 250));

  void _schedule(Duration delay) {
    _debounce?.cancel();
    _debounce = Timer(delay, () => unawaited(_load()));
  }

  void _set(List<SourceEntry> entries, String? profile, [Set<String> watched = const {}]) {
    if (_disposed) return;
    final same =
        profile == _profile &&
        setEquals(watched, _watched) &&
        entries.length == _entries.length &&
        [for (final e in entries) e.key].join('|') == [for (final e in _entries) e.key].join('|');
    _profile = profile;
    if (same) return;
    _entries = entries;
    _watched = watched;
    notifyListeners();
  }

  Future<void> _load() async {
    final sources = _sources;
    final request = ++_request;
    if (sources == null || sources.blocked || sources.profileId == null) {
      _set(const [], null);
      return;
    }
    try {
      await sources.ready;
      if (_disposed || request != _request || sources.blocked || sources.profileId == null) return;
      final profile = sources.profileId!;
      if (_profile != null && profile != _profile) _set(const [], null);
      final recent = await sources.recentRemoteCloudVideos();
      if (_disposed || request != _request || sources.blocked || sources.profileId != profile) return;
      Set<String> watched = const {};
      try {
        final cursors = await sources.repository.progressForEntries(profile, recent.map((entry) => entry.key));
        watched = finishedPublicationKeys(cursors, mode: PublicationMode.watching);
      } on Object catch (error) {
        appLogger.d('NG cloud row: video progress unavailable', error: error);
      }
      if (_disposed || request != _request || sources.blocked || sources.profileId != profile) return;
      _set(recent, profile, watched);
    } on Object catch (error) {
      // Home stays usable while a source index reconnects or is replaced with another profile's.
      appLogger.d('NG cloud row: source index not ready', error: error);
    }
  }

  /// The stand-in card item of [entry].
  static MediaItem itemOf(SourceEntry entry, {bool watched = false}) => MediaItem.plex(
    viewCount: watched ? 1 : null,
    id: '$itemPrefix${entry.sourceId}:${entry.id}',
    kind: MediaKind.movie,
    title: entry.displayTitle,
    year: entry.releaseYear,
    thumbPath: entry.onlinePosterUrl,
    serverId: 'cloud',
    serverName: t.streaming.cloudFiles,
  );

  /// The file behind a stand-in item, or null for an ordinary title.
  SourceEntry? entryFor(MediaItem item) {
    if (!item.id.startsWith(itemPrefix)) return null;
    for (final entry in _entries) {
      if (item.id == itemOf(entry).id) return entry;
    }
    return null;
  }

  /// The cloud row for Home, or null when there are no files left after leaving out the ones [rows] already show.
  HomeRow? rowFor(List<HomeRow> rows) {
    if (_entries.isEmpty) return null;
    final represented = <String>{
      for (final row in rows)
        for (final item in row.items) ...canonicalVideoIdentitiesForMediaItem(item),
    };
    final visible = [
      for (final entry in _entries)
        if (!canonicalVideoIdentitiesForSourceEntry(entry).any(represented.contains)) entry,
    ];
    if (visible.isEmpty) return null;
    return HomeRow(
      id: rowId,
      kind: HomeRowKind.discovery,
      title: t.streaming.cloudFiles,
      shape: HomeCardShape.poster,
      items: [for (final entry in visible) itemOf(entry, watched: _watched.contains(entry.key))],
      minItemsOverride: 1,
    );
  }

  /// [rows] with the cloud row under Keep watching (or first), when there is one.
  List<HomeRow> insertInto(List<HomeRow> rows) {
    final cloud = rowFor(rows);
    if (cloud == null) return rows;
    final at = rows.isNotEmpty && rows.first.kind == HomeRowKind.keepWatching ? 1 : 0;
    return [...rows.take(at), cloud, ...rows.skip(at)];
  }

  /// OK on a cloud card (Keith's `_openEntry`).
  void open(BuildContext context, SourceEntry entry) {
    final custom = onOpen;
    if (custom != null) {
      custom(context, entry);
      return;
    }
    final profile = _profile;
    final sources = _sources;
    if (profile == null || sources == null || sources.profileId != profile || sources.blocked) return;
    unawaited(openCanonicalEntry(context, entry, profile: profile));
  }

  /// "View all": the cloud video shelf of Files & books.
  static void openAll(BuildContext context) {
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          settings: const RouteSettings(name: 'cloud-video-library'),
          builder: (_) => const SourcesScreen(shelf: PublicationShelf.videos),
        ),
      ),
    );
  }

  /// The feed of the app's source index (null where the app has none).
  static NgCloudFeed of(BuildContext context) => NgCloudFeed(context.read<SourceController?>());
}

/// [NgHomeActions] that answers for the cloud cards and leaves every other card to [inner].
class NgCloudHomeActions implements NgHomeActions {
  const NgCloudHomeActions(this.inner, this.feed);

  /// [inner] as it is when there is no cloud feed (tests, a Home built from an injected feed).
  static NgHomeActions wrap(NgHomeActions inner, NgCloudFeed? feed) =>
      feed == null ? inner : NgCloudHomeActions(inner, feed);

  final NgHomeActions inner;
  final NgCloudFeed feed;

  @override
  void open(BuildContext context, MediaItem item, {required bool keepWatching}) {
    final entry = feed.entryFor(item);
    if (entry == null) {
      inner.open(context, item, keepWatching: keepWatching);
    } else {
      feed.open(context, entry);
    }
  }

  @override
  void play(BuildContext context, MediaItem item) {
    final entry = feed.entryFor(item);
    if (entry == null) {
      inner.play(context, item);
    } else {
      feed.open(context, entry);
    }
  }

  @override
  void details(BuildContext context, MediaItem item) {
    final entry = feed.entryFor(item);
    if (entry == null) {
      inner.details(context, item);
    } else {
      feed.open(context, entry);
    }
  }

  @override
  void showMenu(BuildContext focusContext) => inner.showMenu(focusContext);

  @override
  Widget decorate(
    BuildContext context,
    MediaItem item, {
    required bool keepWatching,
    required VoidCallback onRemovedFromKeepWatching,
    required Widget child,
  }) {
    // A cloud file has no server card menu.
    if (feed.entryFor(item) != null) return child;
    return inner.decorate(
      context,
      item,
      keepWatching: keepWatching,
      onRemovedFromKeepWatching: onRemovedFromKeepWatching,
      child: child,
    );
  }

  @override
  Widget? artworkFor(MediaItem item) {
    final entry = feed.entryFor(item);
    return entry == null ? inner.artworkFor(item) : SourceCover(entry: entry);
  }
}
