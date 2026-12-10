import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_hub.dart';
import '../../../media/media_item.dart';
import '../../../mixins/refreshable.dart';
import '../../../mixins/tab_visibility_aware.dart';
import '../../../navigation/main_screen_scope.dart';
import '../../../profiles/active_profile_provider.dart';
import '../../../providers/discover_provider.dart';
import '../../../widgets/system_clock.dart';
import '../../core/home/home_cache.dart';
import '../../core/home/home_feed.dart';
import '../../core/home/home_row.dart';
import '../focus/ng_focus_key.dart';
import '../focus/ng_focus_region.dart';
import '../focus/ng_focus_scope.dart';
import '../theme/ng_tokens.dart';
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

/// The new TV Home (TV-SPEC §9): a rotating spotlight, then Keep watching, Just added, New episodes and the
/// server's hubs, painted from the cache first. It plays the Home tab's part for the shell: refresh on
/// return, full refresh after a rebind, and focus on the first Keep watching card when opened from the rail.
class NgHomeScreen extends StatefulWidget {
  const NgHomeScreen({super.key, this.feed, this.actions, this.showClock = true});

  /// Overrides the feed (tests); by default one over `DiscoverProvider` with the on-device cache.
  final HomeFeed? feed;
  final NgHomeActions? actions;
  final bool showClock;

  @override
  State<NgHomeScreen> createState() => NgHomeScreenState();
}

class NgHomeScreenState extends State<NgHomeScreen>
    with Refreshable, ManualRefreshable, FullRefreshable, TabVisibilityAware, FocusableTab {
  late final HomeFeed _feed;
  late final bool _ownsFeed;
  late final NgHomeActions _actions = widget.actions ?? const AppHomeActions();
  DiscoverProvider? _discover;
  final ScrollController _page = ScrollController();
  final Map<String, ScrollController> _rowScroll = {};
  int _heroIndex = 0;
  int _visibleRows = 4;
  bool _tabVisible = true;
  bool _focusInHero = false;
  DateTime _lastInput = DateTime.now();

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
    }
    _feed.addListener(_onFeed);
    unawaited(_feed.start());
    _rotation = Timer.periodic(NgTokens.tv.heroInterval, (_) => _maybeRotate());
  }

  void _onProfiles() {
    final profiles = _profiles;
    if (profiles != null) _binding.value = profiles.isBinding;
  }

  @override
  void dispose() {
    _rotation?.cancel();
    _feed.removeListener(_onFeed);
    if (_ownsFeed) _feed.dispose();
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
      final picks = _feed.model.spotlight.length;
      if (_heroIndex >= picks) _heroIndex = 0;
    });
    final rows = _feed.model.rows;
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
  void manualRefresh() => unawaited(_discover?.refreshNow());

  @override
  void fullRefresh() => unawaited(_feed.source.load());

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
    final rows = _feed.model.rows;
    final first = rows.isNotEmpty && rows.first.kind == HomeRowKind.keepWatching ? rows.first : null;
    _wantsFirstFocus = first == null;
    if (first != null) {
      _rowScroll[first.id]?.jumpTo(0);
      if (controller.focus(NgHomeKeys.item(first, first.items.first))) return;
    }
    if (_feed.model.spotlight.isNotEmpty && controller.focus(NgSpotlightKeys.play)) return;
    if (rows.isNotEmpty) {
      controller.focusRegion(NgHomeKeys.row(rows.first));
    } else {
      controller.focusRegion(NgSpotlightKeys.region);
    }
  }

  // ---- Spotlight ----

  void _step(int delta) {
    final picks = _feed.model.spotlight.length;
    if (picks < 2) return;
    setState(() => _heroIndex = (_heroIndex + delta) % picks);
  }

  void _maybeRotate() {
    if (!mounted || !_tabVisible || _focusInHero) return;
    if (ModalRoute.of(context)?.isCurrent == false) return;
    if (DateTime.now().difference(_lastInput) < NgTokens.tv.heroIdle) return;
    _step(1);
  }

  bool _onSpotlightKey(NgSpotlightKey key) {
    final picks = _feed.model.spotlight;
    final item = picks.isEmpty ? null : picks[_heroIndex.clamp(0, picks.length - 1)];
    switch (key) {
      case NgSpotlightKey.down:
        final rows = _feed.model.rows;
        if (rows.isEmpty) return true;
        return _focusRow(0);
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
    final rows = _feed.model.rows;
    if (index < 0 || index >= rows.length) return false;
    _ensureRowsVisible(index);
    _scrollPageToRow(index);
    // Lands now when the row is built; otherwise the controller holds it until the row's cards register.
    NgFocusScope.maybeOf(context)?.focusRegion(NgHomeKeys.row(rows[index]));
    return true;
  }

  void _ensureRowsVisible(int focusedRow) {
    final total = _feed.model.rows.length;
    if (focusedRow >= _visibleRows - 2 && _visibleRows < total) {
      setState(() => _visibleRows = (_visibleRows + _rowsPerStep).clamp(0, total));
    }
  }

  double _rowTop(int index) {
    final tokens = NgTokens.tv;
    var top = _feed.model.spotlight.isEmpty ? 56.0 : tokens.heroHeight;
    final rows = _feed.model.rows;
    for (var i = 0; i < index && i < rows.length; i++) {
      top += _rowHeight(rows[i], tokens);
    }
    return top;
  }

  static double _rowHeight(HomeRow row, NgTokens tokens) => 20 + 4 + NgHomeCard.blockHeight(row.shape, tokens) + 20;

  void _scrollPageToRow(int index) {
    if (!_page.hasClients) return;
    final target = index == 0 ? 0.0 : (_rowTop(index) - 18).clamp(0.0, _page.position.maxScrollExtent + 400);
    unawaited(_page.animateTo(target, duration: NgTokens.tv.pageScroll, curve: Curves.easeOutCubic));
  }

  void _scrollRowTo(HomeRow row, int itemIndex) {
    final controller = _rowScroll[row.id];
    if (controller == null || !controller.hasClients) return;
    final tokens = NgTokens.tv;
    final pitch = NgHomeCard.sizeOf(row.shape, tokens).width + tokens.cardGap;
    final target = (itemIndex * pitch).clamp(0.0, controller.position.maxScrollExtent);
    unawaited(controller.animateTo(target, duration: tokens.rowScroll, curve: Curves.easeOutCubic));
  }

  bool _onCardKey(int rowIndex, int itemIndex, NgCardKey key) {
    final rows = _feed.model.rows;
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
          if (_feed.model.spotlight.isNotEmpty) {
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

  ScrollController _scrollFor(HomeRow row) => _rowScroll.putIfAbsent(row.id, ScrollController.new);

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final model = _feed.model;
    final picks = model.spotlight;
    final heroItem = picks.isEmpty ? null : picks[_heroIndex.clamp(0, picks.length - 1)];
    final rows = model.rows.take(_visibleRows).toList();
    // Page content sits right of the rail at rest; x positions in the spec are screen positions.
    final left = tokens.contentLeft - tokens.railRestWidth;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent || event is KeyRepeatEvent) {
          _lastInput = DateTime.now();
          _wantsFirstFocus = false;
        }
        return KeyEventResult.ignored;
      },
      child: ColoredBox(
        color: tokens.base,
        child: Stack(
          children: [
            NgSpotlightBackdrop(
              item: heroItem,
              left: 300 - tokens.railRestWidth,
              height: 320,
              art: heroItem == null ? null : _actions.artworkFor(heroItem),
            ),
            NgFocusRegion(
              regionKey: NgHomeKeys.root,
              child: SingleChildScrollView(
                controller: _page,
                physics: const NeverScrollableScrollPhysics(),
                clipBehavior: Clip.none,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (picks.isNotEmpty)
                      Focus(
                        canRequestFocus: false,
                        skipTraversal: true,
                        onFocusChange: (focused) => _focusInHero = focused,
                        child: SizedBox(
                          height: tokens.heroHeight - 8,
                          child: Padding(
                            padding: EdgeInsets.only(left: left),
                            child: NgSpotlight(
                              picks: picks,
                              index: _heroIndex,
                              kicker: (item) => _kickerFor(item),
                              onKey: _onSpotlightKey,
                              onStep: _step,
                            ),
                          ),
                        ),
                      )
                    else
                      const SizedBox(height: 56),
                    if (picks.isNotEmpty) const SizedBox(height: 8),
                    if (rows.isEmpty && _feed.isWaiting) _NgPlaceholderRows(left: left),
                    if (rows.isEmpty && !_feed.isWaiting)
                      Padding(
                        padding: EdgeInsets.only(left: left, top: 24),
                        child: Text(t.discover.addMediaToLibraries, style: tokens.body),
                      ),
                    for (var r = 0; r < rows.length; r++) _buildRow(rows[r], r, left, tokens),
                    const SizedBox(height: 120),
                  ],
                ),
              ),
            ),
            if (widget.showClock)
              Positioned(
                top: 18,
                right: tokens.contentRightInset,
                child: SystemClock(style: tokens.meta),
              ),
          ],
        ),
      ),
    );
  }

  String _kickerFor(MediaItem item) {
    final justAdded =
        _feed.model.rows.any((r) => r.kind == HomeRowKind.justAddedMovies) &&
        item.addedAt != null &&
        DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(item.addedAt! * 1000)).inDays <= 7;
    return justAdded ? t.ng.heroJustAdded : t.ng.heroPick;
  }

  Widget _buildRow(HomeRow row, int rowIndex, double left, NgTokens tokens) {
    final size = NgHomeCard.sizeOf(row.shape, tokens);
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
                height: 20,
                child: Text(row.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: tokens.rowTitle),
              ),
            ),
            const SizedBox(height: 4),
            SizedBox(
              height: NgHomeCard.blockHeight(row.shape, tokens),
              child: ClipRect(
                clipper: const _RowClip(),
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
                        focusKey: NgHomeKeys.item(row, item),
                        onKey: (key) => _onCardKey(rowIndex, i, key),
                        onFocused: () {
                          _ensureRowsVisible(rowIndex);
                          _scrollRowTo(row, i);
                        },
                        artwork: _actions.artworkFor(item),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Clips a row's cards horizontally at the page edge while leaving room for the focus scale and glow.
class _RowClip extends CustomClipper<Rect> {
  const _RowClip();

  @override
  Rect getClip(Size size) => Rect.fromLTRB(-4, -24, size.width + 4, size.height + 24);

  @override
  bool shouldReclip(covariant CustomClipper<Rect> oldClipper) => false;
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
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [row(tokens.landscapeSize, 5), row(tokens.posterSize, 8)],
    );
  }
}
