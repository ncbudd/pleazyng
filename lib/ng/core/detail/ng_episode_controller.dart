import 'package:flutter/foundation.dart';

import '../../../media/media_item.dart';
import '../../../media/media_role.dart';
import '../../../media/media_kind.dart';
import '../../../media/title_copies.dart';
import '../../../utils/external_ids.dart';
import '../../../utils/app_logger.dart';
import '../titles/library_roles.dart';
import '../titles/title_group.dart';
import 'ng_detail_controller.dart';
import 'ng_versions.dart';

/// The data of one episode page (det-02). It starts from the card's item; the full metadata, the season, the
/// season's episodes and the show each load on their own, and the page draws what is there.
class NgEpisodeController extends ChangeNotifier {
  NgEpisodeController({required MediaItem item, required this.source}) : _item = item {
    _setGroup(TitleGroup.single(item, role: _roleOf(item)));
  }

  final NgDetailSource source;

  MediaItem _item;
  late TitleGroup _group;
  late List<NgVersionOption> _options;
  MediaItem? _season;
  MediaItem? _show;
  List<MediaItem> _episodes = const [];
  bool _loadedFull = false;
  bool _familyDone = false;
  bool _gone = false;
  bool _disposed = false;

  MediaItem get item => _item;

  /// Every way to play the episode, best first, 3D last.
  List<NgVersionOption> get options => _options;
  bool get watched => _item.isWatched;
  bool get loadedFull => _loadedFull;

  /// The season, its episodes and the show have been asked for (they may not all have answered).
  bool get familyLoaded => _familyDone;

  /// Guest cast and crew: directors first, then the cast in billing order (the show's rule).
  List<NgPerson> get people {
    final out = <NgPerson>[];
    final directors = _item.directorRoles ?? const <MediaRole>[];
    for (final d in directors) {
      out.add(NgPerson(id: d.id, name: d.tag, thumbPath: d.thumbPath, isDirector: true));
    }
    if (directors.isEmpty) {
      for (final name in _item.directors ?? const <String>[]) {
        out.add(NgPerson(id: null, name: name, isDirector: true));
      }
    }
    for (final r in _item.roles ?? const <MediaRole>[]) {
      out.add(NgPerson(id: r.id, name: r.tag, role: r.role, thumbPath: r.thumbPath));
    }
    return out;
  }

  /// The server answered that the episode is not there (any more).
  bool get isGone => _gone;

  /// Only the card is known.
  bool get isLoading => !_loadedFull && (_item.mediaVersions ?? const []).isEmpty;
  MediaItem? get season => _season;
  MediaItem? get show => _show;

  /// Every episode of the season, in the server's order (empty until loaded).
  List<MediaItem> get episodes => _episodes;

  /// The other episodes for "More from Season N": the ones after this episode first, then the earlier ones.
  List<MediaItem> get others {
    final i = _episodes.indexWhere((e) => e.globalKey == _item.globalKey);
    if (i < 0) return _episodes;
    return [..._episodes.skip(i + 1), ..._episodes.take(i)];
  }

  int? get seasonNumber => _season?.index ?? _item.parentIndex;
  int? get episodeNumber => _item.index;

  /// The show's name: from the show once it is loaded, else what the episode card carried.
  String? get showTitle => _show?.displayTitle ?? _item.grandparentTitle;

  static NgLibraryRole _roleOf(MediaItem item) =>
      item.libraryTitle == null ? NgLibraryRole.standard : detectLibraryRole(item.libraryTitle!);

  void _setGroup(TitleGroup group) {
    _group = group;
    _options = ngVersionOptions(group);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<T?> _guard<T>(String what, Future<T> Function() run) async {
    try {
      return await run();
    } catch (error, stackTrace) {
      appLogger.w('NG episode: $what failed', error: error, stackTrace: stackTrace);
      return null;
    }
  }

  /// Starts every load. Safe to call once.
  /// Reads the episode again after playback: Resume, time left and the watched mark follow.
  Future<void> refreshProgress() async {
    if (_disposed || _gone) return;
    final full = await _guard('refresh', () => source.full(_item));
    if (_disposed || full == null) return;
    _item = full;
    _replacePrimary();
    _notify();
    await _loadCopies();
  }

  Future<void> load() async {
    await Future.wait([_loadFull(), _loadFamily()]);
  }

  Future<void> _loadFull() async {
    var answered = true;
    final full = await _guard('metadata', () async {
      try {
        return await source.full(_item);
      } catch (_) {
        answered = false;
        rethrow;
      }
    });
    if (_disposed) return;
    _loadedFull = true;
    if (full != null) {
      _item = full;
      _replacePrimary();
    } else if (answered) {
      _gone = true;
    }
    _notify();
    if (!_gone) await _loadCopies();
  }

  void _replacePrimary() {
    _setGroup(
      TitleGroup([
        TitleCopy(item: _item, role: _roleOf(_item)),
        for (final copy in _group.copies)
          if (copy.item.globalKey != _item.globalKey) copy,
      ]),
    );
  }

  int _generation = 0;

  Future<void> _loadCopies() async {
    if (_item.index == null || _item.parentIndex == null) return;
    final generation = ++_generation;
    final others = await _guard('episode copies', () => source.copies(_item));
    if (_disposed || generation != _generation || others == null) return;
    final ids = ExternalIds.fromMediaMetadata(_item.raw, _item.guid);
    final keys = {_item.globalKey};
    final copies = [TitleCopy(item: _item, role: _roleOf(_item))];
    for (final copy in others) {
      if (copy.kind != MediaKind.episode ||
          copy.serverId == null ||
          copy.index != _item.index ||
          copy.parentIndex != _item.parentIndex ||
          contradicts(ids, ExternalIds.fromMediaMetadata(copy.raw, copy.guid)) ||
          !keys.add(copy.globalKey)) {
        continue;
      }
      copies.add(TitleCopy(item: copy, role: _roleOf(copy)));
    }
    _setGroup(TitleGroup(copies));
    _notify();
  }

  Future<void> _loadFamily() async {
    try {
      final season = await _guard('season', () => source.parent(_item));
      if (_disposed || season == null) return;
      _season = season;
      _notify();
      await Future.wait([_loadEpisodes(season), _loadShow(season)]);
    } finally {
      _familyDone = true;
      _notify();
    }
  }

  Future<void> _loadEpisodes(MediaItem season) async {
    final eps = await _guard('episodes', () => source.children(season));
    if (_disposed || eps == null) return;
    _episodes = eps;
    _notify();
  }

  Future<void> _loadShow(MediaItem season) async {
    final show = await _guard('show', () => source.parent(season));
    if (_disposed || show == null) return;
    _show = show;
    _notify();
  }

  /// Marks the episode watched or not, here at once; the server call is the caller's.
  void applyWatched(bool watched) {
    _item = _item.withWatchedFlag(watched);
    _replacePrimary();
    _episodes = [
      for (final e in _episodes)
        if (e.globalKey == _item.globalKey) e.withWatchedFlag(watched) else e,
    ];
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
