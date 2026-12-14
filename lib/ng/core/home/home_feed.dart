import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../media/media_hub.dart';
import '../../../media/media_item.dart';
import '../../../utils/app_logger.dart';
import 'home_cache.dart';
import 'home_deduper.dart';
import 'home_engine.dart';
import 'home_row.dart';
import 'home_title_key.dart';
import 'spotlight_picker.dart';

/// Where the Home feed reads the server shelves from. The app adapts `DiscoverProvider` to this, so the feed
/// is testable without the whole provider graph.
abstract interface class HomeShelfSource implements Listenable {
  List<MediaItem> get onDeck;
  List<MediaHub> get hubs;

  /// Whether the Continue Watching / Next Up fetch has not finished yet.
  bool get isOnDeckLoading;

  /// Whether the hub fetch has not finished yet.
  bool get areHubsLoading;

  Future<void> load();
}

typedef _Signature = (List<MediaItem>?, List<MediaHub>?, String, bool, HomePartState, HomePartState);

/// How far one of Home's two shelves has got.
enum HomePartState {
  /// Not in yet.
  waiting,

  /// In (a later refresh keeps it in).
  loaded,

  /// Not in after the deadline and one retry; Home shows the rest without it (a late arrival is still taken).
  timedOut,
}

/// Builds Home from a [HomeShelfSource] and keeps a per-profile snapshot so the next open paints at once.
///
/// Progressive: each shelf's rows appear as soon as that shelf is in; nothing waits for both. Until a shelf
/// arrives, the cached snapshot's rows of that kind stand in for it.
///
/// Never stuck: each shelf gets [partTimeout]. A shelf still out at the deadline is asked for once more; still
/// out after that, Home goes on without it (logged, never shown as an error). A profile re-bind that settles
/// while a shelf is out ([binding] going from true to false) also asks once more.
///
/// The spotlight comes from the hub rows. When they are not in after [spotlightFallbackDelay] (and the
/// snapshot has no picks), it takes its picks from Keep watching and the cached recently added rows; the hub
/// picks replace them when the hubs land. A build with both shelves in is saved back to the cache.
class HomeFeed extends ChangeNotifier {
  HomeFeed({
    required this.source,
    required this.cache,
    required this.profileKey,
    required this.titles,
    DateTime Function()? clock,
    this.sources = defaultHomeSources,
    this.configured = false,
    this.binding,
    this.partTimeout = const Duration(seconds: 8),
    this.spotlightFallbackDelay = const Duration(seconds: 3),
  }) : _clock = clock ?? DateTime.now;

  final HomeShelfSource source;
  final bool configured;
  final HomeCacheStore cache;
  final String profileKey;
  final HomeRowTitles titles;
  final List<HomeRowSource> sources;
  final DateTime Function() _clock;

  /// Whether the active profile is being (re-)bound; when it settles with a shelf still out, the feed asks once more.
  final ValueListenable<bool>? binding;
  final Duration partTimeout;
  final Duration spotlightFallbackDelay;

  HomeModel _model = HomeModel.empty;
  HomeSnapshot? _snapshot;
  bool _fromCache = false;
  bool _live = false;
  bool _started = false;
  bool _disposed = false;

  HomePartState _onDeckState = HomePartState.waiting;
  HomePartState _hubsState = HomePartState.waiting;
  Timer? _deadline;
  bool _deadlineRetried = false;
  bool _rebindRetried = false;
  bool _wasBinding = false;
  Timer? _fallbackTimer;
  bool _fallbackDue = false;
  _Signature? _lastSignature;

  HomeModel get model => _model;

  /// Whether [model] is the cached snapshot, not yet replaced by live shelves.
  bool get isFromCache => _fromCache;

  /// Whether [model] came from both shelves.
  bool get isLive => _live;

  HomePartState get onDeckState => _onDeckState;
  HomePartState get hubsState => _hubsState;

  /// Whether nothing is shown yet and a shelf is still on its way.
  bool get isWaiting =>
      _model.isEmpty && (_onDeckState == HomePartState.waiting || _hubsState == HomePartState.waiting);

  bool get _anyWaiting => _onDeckState == HomePartState.waiting || _hubsState == HomePartState.waiting;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    source.addListener(_onSourceChanged);
    binding?.addListener(_onBinding);
    _wasBinding = binding?.value ?? false;
    _readStates();
    _armTimers();
    final snapshot = HomeSnapshot.tryDecode(await cache.read(profileKey));
    if (_disposed) return;
    _snapshot = snapshot;
    if (snapshot != null && !_live && _model.isEmpty) {
      _model = HomeModel(spotlight: snapshot.spotlight, rows: snapshot.rows);
      _fromCache = true;
      notifyListeners();
    }
    _onSourceChanged();
  }

  /// Moves each shelf to loaded once the source says it finished. A shelf that timed out is taken if it lands.
  void _readStates() {
    if (!source.isOnDeckLoading) _onDeckState = HomePartState.loaded;
    if (!source.areHubsLoading) _hubsState = HomePartState.loaded;
  }

  void _armTimers() {
    if (_anyWaiting) {
      _deadline ??= Timer(partTimeout, _onDeadline);
    }
    if (_hubsState == HomePartState.waiting && !_fallbackDue) {
      _fallbackTimer ??= Timer(spotlightFallbackDelay, () {
        _fallbackTimer = null;
        if (_disposed) return;
        _fallbackDue = true;
        _rebuild();
      });
    }
  }

  void _cancelSettledTimers() {
    if (!_anyWaiting) {
      _deadline?.cancel();
      _deadline = null;
    }
    if (_hubsState != HomePartState.waiting) {
      _fallbackTimer?.cancel();
      _fallbackTimer = null;
    }
  }

  String get _waitingNames => [
    if (_onDeckState == HomePartState.waiting) 'Keep watching',
    if (_hubsState == HomePartState.waiting) 'hub rows',
  ].join(' and ');

  void _onDeadline() {
    _deadline = null;
    if (_disposed || !_anyWaiting) return;
    if (!_deadlineRetried) {
      _deadlineRetried = true;
      appLogger.i('Home: $_waitingNames not in after ${partTimeout.inSeconds}s; asking once more');
      _deadline = Timer(partTimeout, _onDeadline);
      unawaited(source.load());
      return;
    }
    appLogger.i('Home: $_waitingNames still not in; showing the rest without them');
    if (_onDeckState == HomePartState.waiting) _onDeckState = HomePartState.timedOut;
    if (_hubsState == HomePartState.waiting) _hubsState = HomePartState.timedOut;
    _cancelSettledTimers();
    _rebuild();
  }

  void _onBinding() {
    if (_disposed) return;
    final now = binding!.value;
    final settled = _wasBinding && !now;
    _wasBinding = now;
    if (!settled || _rebindRetried || !_anyWaiting) return;
    _rebindRetried = true;
    appLogger.i('Home: profile re-bind settled with $_waitingNames still out; asking once more');
    _deadline?.cancel();
    _deadline = Timer(partTimeout, _onDeadline);
    unawaited(source.load());
  }

  void _onSourceChanged() {
    if (_disposed) return;
    _readStates();
    _cancelSettledTimers();
    _rebuild();
  }

  void _rebuild() {
    if (_disposed || !_started) return;
    final onDeck = source.onDeck;
    final hubs = source.hubs;
    // A shelf counts once it finished, or while a refresh still holds the previous pass's items.
    final onDeckIn = _onDeckState == HomePartState.loaded || onDeck.isNotEmpty;
    final hubsIn = _hubsState == HomePartState.loaded || hubs.isNotEmpty;
    final hubsSettled = _hubsState != HomePartState.waiting;
    final snapshot = _snapshot;

    if (!onDeckIn && !hubsIn) {
      // Nothing live yet: keep the snapshot (or nothing). Only a due fallback spotlight, or the hubs giving up,
      // changes the page before a shelf lands.
      final needsFallback = _fallbackDue || hubsSettled;
      if (_fromCache && (snapshot!.spotlight.isNotEmpty || !needsFallback)) return;
      if (!_fromCache && !needsFallback) {
        notifyListeners();
        return;
      }
    }

    final _Signature signature = (
      onDeckIn ? onDeck : null,
      hubsIn ? hubs : null,
      _dayOf(_clock()),
      _fallbackDue,
      _onDeckState,
      _hubsState,
    );
    final last = _lastSignature;
    if (last != null && _sameSignature(last, signature)) return;
    _lastSignature = signature;

    final built = buildHome(
      HomeInputs(
        onDeck: onDeckIn ? onDeck : const [],
        hubs: hubsIn ? hubs : const [],
        titles: titles,
        day: _clock(),
        seed: profileKey,
      ),
      sources: sources,
    );

    // Rows: live where the shelf is in; the snapshot's rows of that kind stand in for a shelf still out.
    final useHubs = configured && hubsIn;
    var rows = useHubs ? configuredHomeRows(hubs) : built.rows;
    final standIns = snapshot == null || useHubs
        ? const <HomeRow>[]
        : [
            if (!onDeckIn) ...snapshot.rows.where((row) => row.kind == HomeRowKind.keepWatching),
            if (!hubsIn) ...snapshot.rows.where((row) => row.kind != HomeRowKind.keepWatching),
          ];

    // Spotlight: the hub picks; else the snapshot's while the hubs are out; else the fallback picks.
    var spotlight = built.spotlight;
    if (spotlight.isEmpty) {
      if (!hubsIn && snapshot != null && snapshot.spotlight.isNotEmpty) {
        spotlight = snapshot.spotlight;
      } else if (_fallbackDue || hubsSettled) {
        spotlight = pickSpotlight(
          [
            ...onDeck,
            for (final row in standIns)
              if (row.kind != HomeRowKind.keepWatching) ...row.items,
          ],
          day: _clock(),
          seed: profileKey,
          fallback: true,
        );
      }
    }

    if (!useHubs && (standIns.isNotEmpty || !identical(spotlight, built.spotlight))) {
      final keepWatching = [...rows, ...standIns].where((row) => row.kind == HomeRowKind.keepWatching).take(1);
      final others = [
        ...rows.where((row) => row.kind != HomeRowKind.keepWatching),
        ...standIns.where((row) => row.kind != HomeRowKind.keepWatching),
      ];
      rows = dedupeHomeRows([...keepWatching, ...others], heroKeys: {for (final item in spotlight) homeTitleKey(item)});
    }

    _model = HomeModel(spotlight: spotlight, rows: rows);
    _fromCache = false;
    _live = _onDeckState == HomePartState.loaded && _hubsState == HomePartState.loaded;
    notifyListeners();
    if (_live) unawaited(_save());
  }

  static bool _sameSignature(_Signature a, _Signature b) {
    return identical(a.$1, b.$1) &&
        identical(a.$2, b.$2) &&
        a.$3 == b.$3 &&
        a.$4 == b.$4 &&
        a.$5 == b.$5 &&
        a.$6 == b.$6;
  }

  static String _dayOf(DateTime time) => '${time.year}-${time.month}-${time.day}';

  Future<void> _save() async {
    final snapshot = HomeSnapshot(savedAt: _clock(), spotlight: _model.spotlight, rows: _model.rows);
    _snapshot = snapshot;
    await cache.write(profileKey, snapshot.encode());
  }

  @override
  void dispose() {
    _disposed = true;
    _deadline?.cancel();
    _fallbackTimer?.cancel();
    source.removeListener(_onSourceChanged);
    binding?.removeListener(_onBinding);
    super.dispose();
  }
}
