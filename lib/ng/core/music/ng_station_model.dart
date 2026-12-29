import 'package:flutter/widgets.dart';
import '../../../media/media_item.dart';

/// A quick start for the station (shuffled tracks, shuffled albums, least played, oldest releases).
@immutable
class NgStationPreset {
  const NgStationPreset({required this.id, required this.label, required this.chosen});

  final String id;
  final String label;
  final bool chosen;
}

@immutable
class NgStationTrack {
  final MediaItem? item;
  const NgStationTrack({this.item, required this.key, required this.title, this.artist, this.artPath, this.serverId});

  final String key;
  final String title;
  final String? artist;
  final String? artPath;
  final String? serverId;
}

@immutable
class NgStationSnapshot {
  const NgStationSnapshot({
    this.isEdit = false,
    this.title = '',
    this.libraries = const [],
    this.libraryKey,
    this.presets = const [],
    this.sort = 'random',
    this.descending = true,
    this.albums = false,
    this.limit = 100,
    this.minutes = 0,
    this.storage = 0,
    this.refreshHours = 0,
    this.wifiOnly = true,
    this.continuous = false,
    this.pinned = false,
    this.canPin = false,
    this.filterCount = 0,
    this.busy = false,
    this.error,
    this.preview = const [],
    this.previewOffline = false,
    this.saved = false,
  });

  final bool isEdit;
  final String title;
  final List<({String key, String label})> libraries;
  final String? libraryKey;
  final List<NgStationPreset> presets;
  final String sort;
  final bool descending;
  final bool albums;
  final int limit;
  final int minutes;
  final int storage;
  final int refreshHours;
  final bool wifiOnly;
  final bool continuous;
  final bool pinned;
  final bool canPin;
  final int filterCount;
  final bool busy;
  final String? error;
  final List<NgStationTrack> preview;
  final bool previewOffline;
  final bool saved;
}

/// The sort values Keith's station rule accepts, with their order on the page.
const ngStationSorts = ['random', 'title', 'addedAt', 'viewCount', 'lastViewedAt', 'rating', 'originallyAvailableAt'];

/// The station builder over Keith's recipe, preview, save, download and delete. Tests pass a fake.
abstract interface class NgStationSource implements Listenable {
  NgStationSnapshot get snapshot;

  void setTitle(String value);
  void applyPreset(String id);
  void setLibrary(String key);
  void setSort(String value);
  void setDescending(bool value);
  void setAlbums(bool value);
  void setLimit(int value);
  void setMinutes(int value);
  void setStorage(int value);
  void setRefreshHours(int value);
  void setWifiOnly(bool value);
  void setContinuous(bool value);
  void setPinned(bool value);

  /// Keith's filter editor (his full filters screen) for the chosen library.
  Future<void> editFilters(BuildContext context);
  Future<void> preview();
  Future<void> save();
  Future<void> play({String? startKey});
  Future<void> download();

  /// Deletes the station being edited; true when it went.
  Future<bool> delete();
}
