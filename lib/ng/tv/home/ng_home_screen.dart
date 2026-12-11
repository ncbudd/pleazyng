import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_hub.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../mixins/refreshable.dart';
import '../../../mixins/tab_visibility_aware.dart';
import '../../../navigation/main_screen_scope.dart';
import '../../../media/media_library.dart';
import '../../../profiles/active_profile_provider.dart';
import '../../../providers/discover_provider.dart';
import '../../../providers/hidden_libraries_provider.dart';
import '../../../providers/libraries_provider.dart';
import '../../../providers/multi_server_provider.dart';
import '../../../services/settings_service.dart';
import '../../../widgets/system_clock.dart';
import '../../core/home/app_home_data_port.dart';
import '../../core/home/home_cache.dart';
import '../../core/home/home_deduper.dart';
import '../../core/home/home_extras.dart';
import '../../core/home/home_feed.dart';
import '../../core/home/home_row.dart';
import '../../core/home/home_engine.dart' show HomeContext;
import '../../core/home/home_title_key.dart';
import '../../core/home/spotlight_picker.dart';
import '../../core/library/ng_library_prefs.dart';
import '../../core/prefs/ng_prefs.dart';
import '../focus/ng_focus_key.dart';
import '../focus/ng_focus_region.dart';
import '../focus/ng_focus_scope.dart';
import '../theme/ng_tokens.dart';
import '../widgets/ng_frost.dart';
import '../widgets/ng_surfaces.dart';
import 'ng_home_actions.dart';
import 'ng_home_cards.dart';
import 'ng_spotlight.dart';

/// Adapts `DiscoverProvider` (Keith's Home data: Continue Watching / Next Up and the server hubs) to the feed.
class DiscoverShelfSource implements HomeShelfSource {
  DiscoverShelfSource(this.discover);

  final DiscoverProvider discover;

  @override
  List<MediaItem> get onDeck => discover.onDeck;

  @override
  List<MediaHub> get hubs => discover.hubs;

  @override
  bool get isOnDeckLoading => discover.isLoading;

  @override
  bool get areHubsLoading => discover.areHubsLoading;

  @override
  Future<void> load() => discover.load();

  @override
  void addListener(VoidCallback listener) => discover.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => discover.removeListener(listener);
}

/// Focus keys of Home.
abstract final class NgHomeKeys {
  static final NgFocusKey root = NgFocusKey('home');

  static NgFocusKey row(HomeRow row) => root.child('row:${_segment(row.id)}');

  static NgFocusKey item(HomeRow homeRow, MediaItem item) => row(homeRow).child('item:${_segment(item.globalKey)}');

  static String _segment(String value) => value.replaceAll('/', '_');
}

/// The new TV Home (TV-SPEC §9, Home v2): a rotating spotlight, then Keep watching, Just added, New episodes,
/// the Home v2 rows (because you watched, seasonal, genres, collections, highly rated not seen) between them and
/// the server's hubs, and discovery last; painted from the cache first. It plays the Home tab's part for the
/// shell: refresh on return, full refresh after a rebind, and focus on the first Keep watching card when opened
/// from the rail.
///
/// The extra rows load lazily, three at a time as focus nears the end of what is shown. All rows are
/// de-duplicated together: a title shows in at most one row besides Keep watching. The spotlight rotates every
/// [NgTokens.heroInterval] only while focus is in the rows and the remote has been idle, never while focus is
/// on it, and stops after [NgTokens.heroCycles] rounds.
class NgHomeScreen extends StatefulWidget {
  const NgHomeScreen({super.key, this.feed, this.extras, this.actions, this.showClock = true, this.clock});

  /// Overrides the feed (tests); by default one over `DiscoverProvider` with the on-device cache.
  final HomeFeed? feed;

  /// Overrides the Home v2 rows (tests); by default loaded from the servers. Null with an injected [feed] means
  /// no extra rows.
  final HomeExtras? extras;
  final NgHomeActions? actions;
  final bool showClock;

  /// The time source for the spotlight's idle rule (tests); defaults to the wall clock.
  final DateTime Function()? clock;

  /// Sort order of a base row among the extra rows ([HomeExtraKind.order]): Keep watching 0, movies 10,
  /// episodes and shows 20, server hubs from 100.
  static int baseOrder(HomeRow row, int hubIndex) => switch (row.kind) {
    HomeRowKind.keepWatching => 0,
    HomeRowKind.justAddedMovies => 10,
    HomeRowKind.newEpisodes => 20,
    HomeRowKind.justAddedShows => 21,
    _ => 100 + hubIndex,
  };

  /// Base rows and extra rows in order, de-duplicated together against the spotlight.
  /// The solid page tone (12-10: the page vignette is gone; see [NgWarmVignette]).
  static const Color pageTone = Color(0xFF121110);

  static List<HomeRow> compose(List<HomeRow> base, List<HomeExtraRow> extras, {List<MediaItem> spotlight = const []}) {
    if (extras.isEmpty) return base;
    base = _topUpKeepWatching(base, extras);
    final ordered = <(int, int, HomeRow)>[];
    var hub = 0;
    for (var i = 0; i < base.length; i++) {
      final row = base[i];
      final order = baseOrder(row, hub);
      if (order >= 100) hub++;
      ordered.add((order, i, row));
    }
    for (var i = 0; i < extras.length; i++) {
      ordered.add((extras[i].order, base.length + i, extras[i].row));
    }
    ordered.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
    return dedupeHomeRows(
      [for (final entry in ordered) entry.$3],
      heroKeys: {for (final item in spotlight) homeTitleKey(item)},
      maxRows: 24,
    );
  }

  /// A Keep watching row shorter than [HomeContext.keepWatchingMin] (a profile with little history and thin hubs)
  /// borrows titles from the LAST extra rows first (so the rows right under it keep theirs), then from the new episodes
  /// and recently added rows. [dedupeHomeRows] then removes whatever it
  /// borrowed from the rows below, so no title shows twice on one screen (R6 H1).
  static List<HomeRow> _topUpKeepWatching(List<HomeRow> base, List<HomeExtraRow> extras) {
    final index = base.indexWhere((row) => row.kind == HomeRowKind.keepWatching);
    if (index < 0 || base[index].items.length >= HomeContext.keepWatchingMin) return base;
    final row = base[index];
    final items = [...row.items];
    final seen = {for (final item in items) homeTitleKey(item)};
    const recent = {HomeRowKind.newEpisodes, HomeRowKind.justAddedShows, HomeRowKind.justAddedMovies};
    final pools = <List<MediaItem>>[
      for (final extra in extras.reversed) extra.row.items,
      for (final r in base)
        if (recent.contains(r.kind)) r.items,
    ];
    for (final pool in pools) {
      for (final item in pool) {
        if (items.length >= HomeContext.keepWatchingMin) break;
        if (item.kind != MediaKind.movie && item.kind != MediaKind.show && item.kind != MediaKind.episode) continue;
        if (seen.add(homeTitleKey(item))) items.add(item);
      }
    }
    return [...base]..[index] = row.copyWith(items: items);
  }

  @override
  State<NgHomeScreen> createState() => NgHomeScreenState();
}

class NgHomeScreenState extends State<NgHomeScreen>
    with Refreshable, ManualRefreshable, FullRefreshable, TabVisibilityAware, FocusableTab {
  late final HomeFeed _feed;
  late final bool _ownsFeed;
  HomeExtras? _extras;

  /// The spotlight picks: the feed's, or, when history and hubs give none (a new profile), picks from the
  /// library-wide extra rows so Home is never bare.
  List<MediaItem> _spotlight = const [];
  String _seed = 'default';
  bool _ownsExtras = false;
  int _extrasWanted = 0;
  List<HomeRow> _rows = const [];

  /// Automatic spotlight steps since the picks last changed; rotation stops at picks x [NgTokens.heroCycles].
  int _autoSteps = 0;
  String _spotlightSignature = '';
  late final NgHomeActions _actions = widget.actions ?? const AppHomeActions();
  DiscoverProvider? _discover;
  final ScrollController _page = ScrollController();
  final Map<String, ScrollController> _rowScroll = {};
  int _heroIndex = 0;

  /// The focused card's item: the hero shows it while focus browses the rows (Nick 12-10: the hero is the caption,
  /// the focused row sits in a fixed band). Null on the hero's own pills, where the spotlight picks rotate.
  MediaItem? _focusItem;
  MediaItem? _pendingFocusItem;
  Timer? _focusDebounce;
  int _visibleRows = 4;
  bool _tabVisible = true;
  late DateTime _lastInput;

  /// Home was asked for its first focus before Keep watching had loaded; it takes it when the row lands,
  /// unless the viewer has pressed a key since.
  bool _wantsFirstFocus = false;
  Timer? _rotation;

  /// The active profile's binding state, for the feed's one retry after a re-bind settles.
  ActiveProfileProvider? _profiles;
  final ValueNotifier<bool> _binding = ValueNotifier(false);

  static const _rowsPerStep = 3;

  @override
  void initState() {
    super.initState();
    _lastInput = _now();
    // Every key counts as input, including the ones a card or the rail handles (they never bubble up here).
    HardwareKeyboard.instance.addHandler(_onAnyKey);
    final injected = widget.feed;
    _ownsFeed = injected == null;
    if (injected != null) {
      _feed = injected;
    } else {
      final discover = context.read<DiscoverProvider>();
      _discover = discover;
      final profiles = context.read<ActiveProfileProvider?>();
      _profiles = profiles;
      if (profiles != null) {
        _binding.value = profiles.isBinding;
        profiles.addListener(_onProfiles);
      }
      final profileId = profiles?.activeId ?? 'default';
      _seed = profileId;
      _feed = HomeFeed(
        binding: _binding,
        source: DiscoverShelfSource(discover),
        cache: const FileHomeCacheStore(),
        profileKey: profileId,
        titles: HomeRowTitles(
          keepWatching: t.ng.keepWatching,
          justAddedMovies: t.ng.justAddedMovies,
          newEpisodes: t.ng.newEpisodes,
          justAddedShows: t.ng.justAddedShows,
        ),
      );
      unawaited(discover.load());
      _extras = _defaultExtras(profileId);
      _ownsExtras = _extras != null;
    }
    _extras ??= widget.extras;
    _extras?.addListener(_onExtras);
    _feed.addListener(_onFeed);
    unawaited(_feed.start());
    _compose();
    _rotation = Timer.periodic(NgTokens.tv.heroInterval, (_) => _maybeRotate());
  }

  HomeExtras? _defaultExtras(String profileId) {
    final servers = context.read<MultiServerProvider?>();
    final libraries = context.read<LibrariesProvider?>();
    if (servers == null || libraries == null) return null;
    final hidden = context.read<HiddenLibrariesProvider?>();
    final prefs = context.read<NgLibraryPrefs?>();
    List<MediaLibrary> visible() => visibleMediaLibraries(
      libraries.libraries,
      hiddenKeys: hidden?.hiddenLibraryKeys ?? const {},
      hideEmpty: SettingsService.instanceOrNull?.read(SettingsService.hideEmptyLibraries) ?? false,
    );
    return HomeExtras(
      port: AppHomeDataPort(servers: servers, libraries: visible, groupsFor: prefs?.groupsFor),
      words: HomeExtrasWords(
        becauseYouWatched: (title) => t.ng.becauseYouWatched(title: title),
        genreForYou: (genre) => t.ng.genreForYou(genre: genre),
        collections: t.ng.collections,
        topRated: t.ng.topRated,
        seasonal: (id) => switch (id) {
          'christmas' => t.ng.forDecember,
          'halloween' => t.ng.forHalloween,
          'thanksgiving' => t.ng.forThanksgiving,
          'valentines' => t.ng.forValentines,
          _ => t.ng.forSummer,
        },
        discovery: t.ng.somethingDifferent,
      ),
      seed: profileId,
    );
  }

  void _onExtras() {
    if (!mounted) return;
    setState(_compose);
  }

  /// Rebuilds the shown rows from the feed and the extra rows.
  void _compose() {
    final model = _feed.model;
    final extraRows = _extras?.rows ?? const <HomeExtraRow>[];
    // The feed's picks, topped up to six from the library-wide extra rows (a profile with thin hubs still gets the
    // S2 pager: one lone pick left the hero without its dots).
    final picks = [...model.spotlight];
    if (picks.length < 6) {
      final have = {for (final item in picks) homeTitleKey(item)};
      final more = pickSpotlight(
        [
          for (final extra in extraRows)
            for (final item in extra.row.items)
              if ((item.kind == MediaKind.movie || item.kind == MediaKind.show) && !have.contains(homeTitleKey(item)))
                item,
        ],
        day: _now(),
        seed: _seed,
        count: 6 - picks.length,
      );
      picks.addAll(more);
    }
    _spotlight = picks;
    _rows = NgHomeScreen.compose(model.rows, extraRows, spotlight: _spotlight);
    final signature = _spotlight.map((item) => item.globalKey).join('|');
    if (signature != _spotlightSignature) {
      _spotlightSignature = signature;
      _autoSteps = 0;
    }
    // The first extra rows start once Home has something to show, or once history and hubs came back
    // empty (a new profile still gets a full Home from library-wide rows).
    if (_extrasWanted == 0 && _extras != null && (model.rows.isNotEmpty || !_feed.isWaiting)) _wantMoreExtras();
  }

  /// Extra rows asked for whose load has not started yet (the request runs in a microtask).
  bool _extrasPending = false;

  void _wantMoreExtras() {
    final extras = _extras;
    if (extras == null || _extrasWanted >= extras.plan.length) return;
    _extrasWanted += _rowsPerStep;
    final wanted = _extrasWanted;
    _extrasPending = true;
    // Outside the build: loading notifies synchronously.
    scheduleMicrotask(() {
      _extrasPending = false;
      if (mounted) unawaited(extras.ensureLoaded(wanted));
    });
  }

  DateTime _now() => (widget.clock ?? DateTime.now)();

  bool _onAnyKey(KeyEvent event) {
    if (event is KeyDownEvent || event is KeyRepeatEvent) {
      _lastInput = _now();
      _wantsFirstFocus = false;
    }
    return false;
  }

  void _onProfiles() {
    final profiles = _profiles;
    if (profiles != null) _binding.value = profiles.isBinding;
  }

  @override
  void dispose() {
    _rotation?.cancel();
    _focusDebounce?.cancel();
    HardwareKeyboard.instance.removeHandler(_onAnyKey);
    _feed.removeListener(_onFeed);
    if (_ownsFeed) _feed.dispose();
    _extras?.removeListener(_onExtras);
    if (_ownsExtras) _extras?.dispose();
    _profiles?.removeListener(_onProfiles);
    _binding.dispose();
    _page.dispose();
    for (final c in _rowScroll.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _onFeed() {
    if (!mounted) return;
    setState(() {
      final picks = _spotlight.length;
      if (_heroIndex >= picks) _heroIndex = 0;
      _compose();
    });
    final rows = _rows;
    if (_wantsFirstFocus && rows.isNotEmpty && rows.first.kind == HomeRowKind.keepWatching) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_wantsFirstFocus || !_tabVisible) return;
        final primary = FocusManager.instance.primaryFocus;
        final inHome = primary?.context?.findAncestorStateOfType<NgHomeScreenState>() == this;
        if (primary == null || primary is FocusScopeNode || inHome) focusActiveTabIfReady();
      });
    }
  }

  // ---- Shell capabilities ----

  @override
  void refresh() {
    final discover = _discover;
    if (discover == null) return;
    if (discover.refreshIfStale()) return;
    unawaited(discover.refreshContinueWatching());
  }

  @override
  void manualRefresh() {
    _resetExtras();
    unawaited(_discover?.refreshNow());
  }

  @override
  void fullRefresh() {
    _resetExtras();
    unawaited(_feed.source.load());
  }

  void _resetExtras() {
    final extras = _extras;
    if (extras == null) return;
    extras.reset();
    _extrasWanted = 0;
    _compose();
  }

  @override
  void primeRefresh() {
    if (_discover?.isLoadInFlight ?? false) return;
    fullRefresh();
  }

  @override
  void onTabShown() {
    _tabVisible = true;
    _discover?.refreshIfStale();
  }

  @override
  void onTabHidden() => _tabVisible = false;

  /// Back to the top: the first Keep watching card, else the spotlight's Play.
  @override
  void focusActiveTabIfReady() {
    if (_page.hasClients) _page.jumpTo(0);
    final controller = NgFocusScope.maybeOf(context);
    if (controller == null) return;
    final rows = _rows;
    final first = rows.isNotEmpty && rows.first.kind == HomeRowKind.keepWatching ? rows.first : null;
    _wantsFirstFocus = first == null;
    if (first != null) {
      _rowScroll[first.id]?.jumpTo(0);
      if (controller.focus(NgHomeKeys.item(first, first.items.first))) return;
    }
    if (_spotlight.isNotEmpty && controller.focus(NgSpotlightKeys.play)) return;
    if (rows.isNotEmpty) {
      controller.focusRegion(NgHomeKeys.row(rows.first));
    } else {
      controller.focusRegion(NgSpotlightKeys.region);
    }
  }

  // ---- Spotlight ----

  void _step(int delta) {
    final picks = _spotlight.length;
    if (picks < 2) return;
    setState(() => _heroIndex = (_heroIndex + delta) % picks);
  }

  /// Whether focus is on a Home row (not the spotlight, the rail or a panel).
  bool get _focusInRows {
    final focused = NgFocusScope.maybeOf(context)?.focusedKey;
    if (focused == null) return false;
    return focused.isWithin(NgHomeKeys.root) && !focused.isWithin(NgSpotlightKeys.region);
  }

  void _maybeRotate() {
    if (!mounted || !_tabVisible) return;
    final picks = _spotlight.length;
    if (picks < 2 || _autoSteps >= picks * NgTokens.tv.heroCycles) return;
    if (!_focusInRows || _focusItem != null) return;
    if (ModalRoute.of(context)?.isCurrent == false) return;
    if (_now().difference(_lastInput) < NgTokens.tv.heroIdle) return;
    _autoSteps++;
    _step(1);
  }

  /// Automatic spotlight steps taken (tests).
  @visibleForTesting
  int get autoSteps => _autoSteps;

  /// The rows shown, in order (tests).
  @visibleForTesting
  List<HomeRow> get rows => _rows;

  bool _onSpotlightKey(NgSpotlightKey key) {
    final picks = _spotlight;
    final item = picks.isEmpty ? null : picks[_heroIndex.clamp(0, picks.length - 1)];
    switch (key) {
      case NgSpotlightKey.down:
        final rows = _rows;
        if (rows.isEmpty) return true;
        return _focusRow(0);
      case NgSpotlightKey.left:
        MainScreenFocusScope.focusSidebarOf(context);
        return true;
      case NgSpotlightKey.play:
        if (item != null) _actions.play(context, item);
        return true;
      case NgSpotlightKey.details:
        if (item != null) _actions.details(context, item);
        return true;
      case NgSpotlightKey.menu:
        return false;
    }
  }

  // ---- Rows ----

  bool _focusRow(int index) {
    final rows = _rows;
    if (index < 0 || index >= rows.length) return false;
    _ensureRowsVisible(index);
    _scrollPageToRow(index);
    // Lands now when the row is built; otherwise the controller holds it until the row's cards register.
    NgFocusScope.maybeOf(context)?.focusRegion(NgHomeKeys.row(rows[index]));
    return true;
  }

  void _ensureRowsVisible(int focusedRow) {
    final total = _rows.length;
    if (focusedRow >= _visibleRows - 2 && _visibleRows < total) {
      setState(() => _visibleRows = (_visibleRows + _rowsPerStep).clamp(0, total));
    }
    // Near the end of what is loaded: the next extra rows.
    if (focusedRow >= total - 3) _wantMoreExtras();
  }

  double _rowTop(int index) {
    final tokens = NgTokens.tv;
    var top = _spotlight.isEmpty ? 56.0 : NgSpotlightLayout.height;
    final rows = _rows;
    for (var i = 0; i < index && i < rows.length; i++) {
      top += _rowHeight(rows[i], tokens);
    }
    return top;
  }

  /// The shared [NgRowPitch]: title, gap, the card block with its caption band, then the gap to the next row.
  static double _rowHeight(HomeRow row, NgTokens tokens) =>
      NgRowPitch.of(row.shape, tokens, size: cardSize(row, tokens));

  /// The card size of [row]: always the S2 size (S2-SPEC dimensions are binding; a short row stays short).
  static Size cardSize(HomeRow row, NgTokens tokens) => NgHomeCard.sizeOf(row.shape, tokens);

  void _scrollPageToRow(int index) {
    if (!_page.hasClients) return;
    // The focused row lives in the band where Keep watching rests: the rows scroll up through it.
    final target = index == 0 ? 0.0 : (_rowTop(index) - _rowTop(0)).clamp(0.0, _page.position.maxScrollExtent);
    unawaited(_page.animateTo(target, duration: NgTokens.tv.pageScroll, curve: Curves.easeOutCubic));
  }

  void _scrollRowTo(HomeRow row, int itemIndex) {
    final controller = _rowScroll[row.id];
    if (controller == null || !controller.hasClients) return;
    final tokens = NgTokens.tv;
    final pitch = cardSize(row, tokens).width + tokens.cardGap;
    // The row stops when the rest fits: its last card ends at the right safe edge (R6 H3), never a void after it.
    final left = tokens.contentLeft - tokens.railRestWidth;
    final contentEnd = left + row.items.length * pitch - tokens.cardGap;
    final lastStop = contentEnd - (controller.position.viewportDimension - tokens.contentRightInset);
    final target = (itemIndex * pitch).clamp(0.0, lastStop.clamp(0.0, controller.position.maxScrollExtent));
    unawaited(controller.animateTo(target, duration: tokens.rowScroll, curve: Curves.easeOutCubic));
  }

  bool _onCardKey(int rowIndex, int itemIndex, NgCardKey key) {
    final rows = _rows;
    final row = rows[rowIndex];
    final item = row.items[itemIndex];
    final controller = NgFocusScope.of(context);
    switch (key) {
      case NgCardKey.left:
        if (itemIndex == 0) {
          MainScreenFocusScope.focusSidebarOf(context);
        } else {
          controller.focus(NgHomeKeys.item(row, row.items[itemIndex - 1]));
        }
        return true;
      case NgCardKey.right:
        if (itemIndex + 1 < row.items.length) controller.focus(NgHomeKeys.item(row, row.items[itemIndex + 1]));
        return true;
      case NgCardKey.up:
        if (rowIndex == 0) {
          _heroReleased();
          if (_spotlight.isNotEmpty) {
            if (_page.hasClients) {
              unawaited(_page.animateTo(0, duration: NgTokens.tv.pageScroll, curve: Curves.easeOutCubic));
            }
            controller.focus(NgSpotlightKeys.play);
          }
          return true;
        }
        _focusRow(rowIndex - 1);
        return true;
      case NgCardKey.down:
        _focusRow(rowIndex + 1);
        return true;
      case NgCardKey.select:
        _actions.open(context, item, keepWatching: row.kind == HomeRowKind.keepWatching);
        return true;
      case NgCardKey.play:
        _actions.play(context, item);
        return true;
      case NgCardKey.menu:
        final focusContext = FocusManager.instance.primaryFocus?.context;
        if (focusContext != null) _actions.showMenu(focusContext);
        return true;
    }
  }

  /// The hero follows the focused card, after a short pause so quick scrolling does not flicker it.
  void _heroFollows(MediaItem item) {
    // Collections and playlists have no hero of their own: the hero keeps the last title.
    if (item.kind == MediaKind.collection || item.kind == MediaKind.playlist) return;
    if (_pendingFocusItem == item) return;
    _pendingFocusItem = item;
    _focusDebounce?.cancel();
    _focusDebounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted || _pendingFocusItem == null) return;
      setState(() => _focusItem = _pendingFocusItem);
    });
  }

  void _heroReleased() {
    _focusDebounce?.cancel();
    _pendingFocusItem = null;
    if (_focusItem != null) setState(() => _focusItem = null);
  }

  ScrollController _scrollFor(HomeRow row) => _rowScroll.putIfAbsent(row.id, ScrollController.new);

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    // While focus browses the rows, the hero shows the focused card's item (a one-item pick list: no pager).
    final focusItem = _focusItem;
    final picks = focusItem != null ? [focusItem] : _spotlight;
    final heroIndex = focusItem != null ? 0 : _heroIndex;
    final heroItem = picks.isEmpty ? null : picks[heroIndex.clamp(0, picks.length - 1)];
    final rows = _rows.take(_visibleRows).toList();
    // Page content sits right of the rail at rest; x positions in the spec are screen positions.
    final left = tokens.contentLeft - tokens.railRestWidth;
    final rowsTop = _spotlight.isEmpty && focusItem == null ? 56.0 : NgSpotlightLayout.height;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      // Always the whole page, whatever is in it (an empty Home once drew as a small box mid-screen).
      // Transparent: the shell's one vignette runs under the rail and the page alike, so there is no seam at the
      // rail's edge (S2: no strip behind the rail).
      child: SizedBox.expand(
        child: Stack(
          // Unclipped: the art runs on under the rail, to the screen's left edge (S2).
          clipBehavior: Clip.none,
          children: [
            // The hero never goes away while browsing (Nick 12-10): its art stays under the rows.
            NgSpotlightBackdrop(
              item: heroItem,
              left: -tokens.railRestWidth,
              height: NgSpotlightBackdrop.boxHeight,
              art: heroItem == null ? null : _actions.artworkFor(heroItem),
            ),
            NgFocusRegion(
              regionKey: NgHomeKeys.root,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  // The rows scroll up through a fixed band under the hero; what passes above it is cut under the
                  // hero's pills (the row above the focused one is gone, the next peeks at the bottom).
                  Positioned.fill(
                    child: ClipRect(
                      clipper: _RowsViewportClip(top: rowsTop - 20),
                      child: SingleChildScrollView(
                        controller: _page,
                        physics: const NeverScrollableScrollPhysics(),
                        clipBehavior: Clip.none,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(height: rowsTop),
                            if (rows.isEmpty && (_feed.isWaiting || (_extras?.isAnyLoading ?? false) || _extrasPending))
                              _NgPlaceholderRows(left: left),
                            if (rows.isEmpty &&
                                !_feed.isWaiting &&
                                !(_extras?.isAnyLoading ?? false) &&
                                !_extrasPending)
                              Padding(
                                padding: EdgeInsets.only(left: left, top: 24),
                                child: Text(t.discover.addMediaToLibraries, style: tokens.body),
                              ),
                            for (var r = 0; r < rows.length; r++) _buildRow(rows[r], r, left, tokens),
                            const SizedBox(height: 520),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (picks.isNotEmpty)
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      height: NgSpotlightLayout.height,
                      child: Focus(
                        canRequestFocus: false,
                        skipTraversal: true,
                        child: Padding(
                          padding: EdgeInsets.only(left: left),
                          child: NgSpotlight(
                            picks: picks,
                            index: heroIndex,
                            kicker: (item) => _kickerFor(item),
                            onKey: _onSpotlightKey,
                            onStep: _step,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            // The row peeking at the bottom fades out over its last 24 dp, so the cut reads as meant.
            Positioned(
              left: -tokens.railRestWidth,
              right: 0,
              bottom: 0,
              height: 24,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [tokens.base.withValues(alpha: 0), tokens.base],
                    ),
                  ),
                ),
              ),
            ),
            if (widget.showClock) const Positioned(top: 0, right: 0, child: NgClockTone()),
            if (widget.showClock)
              Positioned(
                top: 27,
                right: tokens.contentRightInset,
                child: _ClockFormat(
                  child: SystemClock(
                    style: tokens
                        .text(13, 18, tokens.textPrimary, weight: FontWeight.w600)
                        .copyWith(
                          shadows: const [Shadow(color: Color(0xBF000000), blurRadius: 8, offset: Offset(0, 1))],
                        ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _kickerFor(MediaItem item) {
    final justAdded =
        _rows.any((r) => r.kind == HomeRowKind.justAddedMovies) &&
        item.addedAt != null &&
        DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(item.addedAt! * 1000)).inDays <= 7;
    return justAdded ? t.ng.heroJustAdded : t.ng.heroPick;
  }

  Widget _buildRow(HomeRow row, int rowIndex, double left, NgTokens tokens) {
    final size = cardSize(row, tokens);
    final keepWatching = row.kind == HomeRowKind.keepWatching;
    return SizedBox(
      key: ValueKey('ng-row-${row.id}'),
      height: _rowHeight(row, tokens),
      child: NgFocusRegion(
        regionKey: NgHomeKeys.row(row),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(left: left),
              child: SizedBox(
                height: NgRowPitch.titleHeight,
                child: Text(row.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: tokens.rowTitle),
              ),
            ),
            const SizedBox(height: NgRowPitch.titleGap),
            SizedBox(
              height: NgHomeCard.blockHeight(row.shape, tokens, size: size),
              child: ClipRect(
                // Cut at the content's left edge (less the focus ring and lift), so the card scrolled past never
                // shows as a sliver beside the rail.
                clipper: _RowClip(left: left - 10),
                child: NgDimRow(
                  child: ListView.separated(
                    controller: _scrollFor(row),
                    scrollDirection: Axis.horizontal,
                    physics: const NeverScrollableScrollPhysics(),
                    clipBehavior: Clip.none,
                    padding: EdgeInsets.only(left: left, right: tokens.contentRightInset + size.width),
                    itemCount: row.items.length,
                    separatorBuilder: (context, index) => SizedBox(width: tokens.cardGap),
                    itemBuilder: (context, i) {
                      final item = row.items[i];
                      return _actions.decorate(
                        context,
                        item,
                        keepWatching: keepWatching,
                        onRemovedFromKeepWatching: () => unawaited(_discover?.refreshContinueWatching()),
                        child: NgHomeCard(
                          item: item,
                          shape: row.shape,
                          size: size,
                          focusKey: NgHomeKeys.item(row, item),
                          onKey: (key) => _onCardKey(rowIndex, i, key),
                          captionOnFocus: false,
                          onFocused: () {
                            _ensureRowsVisible(rowIndex);
                            _scrollRowTo(row, i);
                            _heroFollows(item);
                          },
                          artwork: _actions.artworkFor(item),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The rows' viewport: everything above [top] is cut (it has scrolled up behind the hero); sides stay open for the
/// focus ring and the art under the rail.
class _RowsViewportClip extends CustomClipper<Rect> {
  const _RowsViewportClip({required this.top});

  final double top;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(-400, top, size.width + 400, size.height + 100);

  @override
  bool shouldReclip(covariant _RowsViewportClip oldClipper) => oldClipper.top != top;
}

/// Clips a row's cards horizontally at the page edge while leaving room for the focus scale and glow.
class _RowClip extends CustomClipper<Rect> {
  const _RowClip({required this.left});

  final double left;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(left, -24, size.width + 4, size.height + 24);

  @override
  bool shouldReclip(covariant _RowClip oldClipper) => oldClipper.left != left;
}

/// Quiet static stand-ins in the card shapes while nothing is cached yet; never a shimmer.
class _NgPlaceholderRows extends StatelessWidget {
  const _NgPlaceholderRows({required this.left});

  final double left;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    Widget row(Size size, int count) => Padding(
      padding: EdgeInsets.only(left: left, bottom: 44, top: 24),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        child: Row(
          children: [
            for (var i = 0; i < count; i++)
              Container(
                width: size.width,
                height: size.height,
                margin: EdgeInsets.only(right: tokens.cardGap),
                decoration: BoxDecoration(
                  color: tokens.placeholder,
                  borderRadius: BorderRadius.circular(tokens.landscapeRadius),
                ),
              ),
          ],
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [row(tokens.landscapeSize, 5), row(tokens.posterSize, 8)],
    );
  }
}

/// Applies the clock choice of [NgPrefs] (12 or 24 hours) to the clock inside; "system" leaves it alone.
class _ClockFormat extends StatelessWidget {
  const _ClockFormat({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => switch (NgPrefs.clock) {
    NgClockFormat.system => child,
    final f => MediaQuery(
      data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: f == NgClockFormat.h24),
      child: child,
    ),
  };
}
