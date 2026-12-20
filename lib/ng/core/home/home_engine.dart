import 'package:flutter/foundation.dart';

import '../../../media/media_hub.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import 'home_deduper.dart';
import 'home_row.dart';
import 'home_row_builders.dart';
import 'home_title_key.dart';
import 'spotlight_picker.dart';

/// What the engine builds Home from: the server's Continue Watching / Next Up shelf and its home hubs.
@immutable
class HomeInputs {
  const HomeInputs({
    required this.onDeck,
    required this.hubs,
    required this.titles,
    required this.day,
    required this.seed,
  });

  final List<MediaItem> onDeck;
  final List<MediaHub> hubs;
  final HomeRowTitles titles;

  /// The local day; the spotlight and row order are stable within it.
  final DateTime day;

  /// Per-profile seed, so two profiles get different picks.
  final String seed;
}

/// A built Home: the spotlight picks and the rows under it, already de-duplicated.
@immutable
class HomeModel {
  const HomeModel({required this.spotlight, required this.rows});

  static const empty = HomeModel(spotlight: [], rows: []);

  final List<MediaItem> spotlight;
  final List<HomeRow> rows;

  bool get isEmpty => spotlight.isEmpty && rows.isEmpty;
}

/// The derived facts sources share, computed once per build.
class HomeContext {
  HomeContext(this.inputs);

  final HomeInputs inputs;

  late final Set<String> watchedShows = watchedShowKeys(inputs.onDeck, inputs.hubs);

  late final ({List<MediaItem> items, bool personal}) newEpisodes = buildNewEpisodes(
    inputs.hubs,
    watchedShowKeys: watchedShows,
  );

  /// Keep watching: on deck first, then (12-10, a short row left half the screen empty) topped up to
  /// [keepWatchingMin] cards with new episodes of the user's shows, else recently added movies, else the other hubs (7: five whole cards
  /// and a peek on the 1200 canvas).
  static const int keepWatchingMin = 7;

  late final List<MediaItem> keepWatching = () {
    final base = buildKeepWatching(inputs.onDeck);
    if (base.isEmpty || base.length >= keepWatchingMin) return base;
    final seen = {for (final item in base) homeTitleKey(item)};
    final result = [...base];
    // New episodes first, then recently added movies, then anything the server's other hubs offer: Keep watching
    // never leaves the row mostly empty (Nick 12-10, two cards on a 1200 dp row).
    final pools = <Iterable<MediaItem>>[
      newEpisodes.items,
      buildJustAddedMovies(inputs.hubs),
      for (final hub in passThroughHubs(inputs.hubs)) hub.items,
    ];
    for (final pool in pools) {
      for (final item in pool) {
        if (result.length >= keepWatchingMin) break;
        if (item.kind == MediaKind.collection || item.kind == MediaKind.playlist) continue;
        if (seen.add(homeTitleKey(item))) result.add(item);
      }
    }
    return result;
  }();

  /// The cards Keep watching borrowed from the new episodes, so that row does not repeat them.
  late final Set<String> keepWatchingKeys = {
    for (final item in keepWatching.skip(buildKeepWatching(inputs.onDeck).length)) homeTitleKey(item),
  };
}

/// One kind of Home row. R1 ships Keep watching, Just added movies, New episodes and the server's own hubs;
/// R2 adds genre, collection, because-you-watched and seasonal sources to [defaultHomeSources] in slot
/// order, and the de-duplication and row limits apply to them unchanged.
abstract interface class HomeRowSource {
  List<HomeRow> build(HomeContext context);
}

class KeepWatchingSource implements HomeRowSource {
  const KeepWatchingSource();

  @override
  List<HomeRow> build(HomeContext context) {
    final items = context.keepWatching;
    if (items.isEmpty) return const [];
    return [
      HomeRow(
        id: 'keep-watching',
        kind: HomeRowKind.keepWatching,
        title: context.inputs.titles.keepWatching,
        shape: HomeCardShape.landscape,
        items: items,
        resumeKeys: {for (final item in buildKeepWatching(context.inputs.onDeck)) item.globalKey},
      ),
    ];
  }
}

class JustAddedMoviesSource implements HomeRowSource {
  const JustAddedMoviesSource();

  @override
  List<HomeRow> build(HomeContext context) => [
    HomeRow(
      id: 'just-added-movies',
      kind: HomeRowKind.justAddedMovies,
      title: context.inputs.titles.justAddedMovies,
      shape: HomeCardShape.poster,
      items: buildJustAddedMovies(context.inputs.hubs),
    ),
  ];
}

class NewEpisodesSource implements HomeRowSource {
  const NewEpisodesSource();

  @override
  List<HomeRow> build(HomeContext context) {
    final result = context.newEpisodes;
    final rest = [
      for (final item in result.items)
        if (!context.keepWatchingKeys.contains(homeTitleKey(item))) item,
    ];
    // The cards Keep watching borrowed leave this row, unless that would leave it too short to show.
    final items = rest.length >= 6 ? rest : result.items;
    return [
      HomeRow(
        id: result.personal ? 'new-episodes' : 'just-added-shows',
        kind: result.personal ? HomeRowKind.newEpisodes : HomeRowKind.justAddedShows,
        title: result.personal ? context.inputs.titles.newEpisodes : context.inputs.titles.justAddedShows,
        shape: HomeCardShape.landscape,
        items: items,
      ),
    ];
  }
}

/// The server's own hubs (Plex "Top in Movies", "More in Drama"…) that Home does not already build.
class ServerHubsSource implements HomeRowSource {
  const ServerHubsSource({this.max = 8});

  final int max;

  @override
  List<HomeRow> build(HomeContext context) => [
    for (final hub in passThroughHubs(context.inputs.hubs).take(max))
      HomeRow(
        id: 'hub:${hub.serverId ?? ''}:${hub.identifier ?? hub.id}',
        kind: HomeRowKind.serverHub,
        title: hub.title,
        shape: shapeForHub(hub),
        items: hub.items,
      ),
  ];
}

/// The R1 row order: slots 1-3 fixed, then the server hubs.
const List<HomeRowSource> defaultHomeSources = [
  KeepWatchingSource(),
  JustAddedMoviesSource(),
  NewEpisodesSource(),
  ServerHubsSource(),
];

/// Spotlight candidates: everything the rows offer that is a movie or a show; episodes count as their show
/// only when the hub carried the show itself.
List<MediaItem> spotlightCandidates(HomeInputs inputs) => [
  ...buildJustAddedMovies(inputs.hubs),
  for (final hub in inputs.hubs)
    if (!hub.isContinueWatchingHub && !hub.isNextUpHub)
      for (final item in hub.items)
        if (item.kind == MediaKind.movie || item.kind == MediaKind.show) item,
];

/// Builds Home from [inputs]: six spotlight picks, then each source's rows in order, de-duplicated so a
/// title shows at most twice (Keep watching plus once more; a spotlight pick counts as its once more).
HomeModel buildHome(HomeInputs inputs, {List<HomeRowSource> sources = defaultHomeSources, int maxRows = 16}) {
  final spotlight = pickSpotlight(spotlightCandidates(inputs), day: inputs.day, seed: inputs.seed);
  final context = HomeContext(inputs);
  final rows = [for (final source in sources) ...source.build(context)];
  final heroKeys = {for (final item in spotlight) homeTitleKey(item)};
  return HomeModel(
    spotlight: spotlight,
    rows: dedupeHomeRows(rows, heroKeys: heroKeys, maxRows: maxRows),
  );
}
