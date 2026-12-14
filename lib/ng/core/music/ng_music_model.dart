import 'package:flutter/widgets.dart' show BuildContext;
import 'package:flutter/foundation.dart';

import '../../../media/media_item.dart';

/// What a card of the Music page stands for. OK plays or opens it, Hold OK offers more.
enum NgMusicCardKind { album, artist, track, playlist, station, radio, recipe, pin }

/// One card of a Music row (`mus-01`): a square cover, a title and one line under it.
@immutable
class NgMusicCard {
  const NgMusicCard({
    required this.key,
    required this.title,
    required this.kind,
    this.subtitle,
    this.item,
    this.artPath,
    this.serverId,
    this.onOpen,
    this.onMenu,
  });

  /// Unique inside its row.
  final String key;
  final String title;
  final String? subtitle;
  final NgMusicCardKind kind;

  /// The album, artist or track the card stands for, when there is one (the item menu belongs to it).
  final MediaItem? item;

  /// The cover to draw (a server picture path).
  final String? artPath;
  final String? serverId;

  /// What OK does: plays it or opens its page. The source knows how (it holds the track list, the offline flag, the
  /// pin to resolve); the page only calls it.
  final Future<void> Function(BuildContext context)? onOpen;

  /// Hold OK for a card whose menu is not the item menu (a pin: open or unpin). A card with only an [item] gets
  /// the app's item menu instead.
  final Future<void> Function(BuildContext context)? onMenu;
}

/// A row of cards: a title and the cards under it.
@immutable
class NgMusicRow {
  const NgMusicRow({required this.id, required this.title, required this.cards, this.caption});

  /// The shelf id (`pins`, `recent`, `server`, ...): Keith's shelf keys, so a saved layout still applies.
  final String id;
  final String title;
  final List<NgMusicCard> cards;

  /// A quiet line next to the title ("From Tower").
  final String? caption;
}

/// A shelf as the arrange dialog lists it.
@immutable
class NgMusicShelf {
  const NgMusicShelf({required this.id, required this.title, required this.hidden});

  final String id;
  final String title;
  final bool hidden;
}

/// What Most played is counted by.
enum NgMusicChartBy { tracks, albums, artists }

/// Everything the Music home draws.
@immutable
class NgMusicHomeSnapshot {
  const NgMusicHomeSnapshot({
    this.rows = const [],
    this.shelves = const [],
    this.loading = false,
    this.failed = false,
    this.stations = const [],
    this.headline,
    this.chartDays = 30,
    this.chartBy = NgMusicChartBy.tracks,
    this.canReadNfc = false,
    this.canGuestDj = true,
  });

  /// The rows of For you, in the saved order, hidden shelves left out.
  final List<NgMusicRow> rows;

  /// Every shelf, in the saved order, with its hidden flag (the arrange dialog).
  final List<NgMusicShelf> shelves;
  final bool loading;
  final bool failed;

  /// The Stations tab: your stations and the server's radios.
  final List<NgMusicRow> stations;

  /// "4,120 albums on Tower", when the source knows it.
  final String? headline;
  final int chartDays;
  final NgMusicChartBy chartBy;
  final bool canReadNfc;
  final bool canGuestDj;

  bool get isEmpty => rows.every((r) => r.cards.isEmpty);
}

/// The data of the Music home. The app version reads Keith's music store, pins, recommendations and downloads; tests
/// feed a snapshot.
abstract interface class NgMusicHomeSource implements Listenable {
  NgMusicHomeSnapshot get snapshot;

  Future<void> reload();

  /// Moves a shelf up (-1) or down (+1) in the saved layout.
  Future<void> moveShelf(String id, int delta);

  /// Shows or hides a shelf.
  Future<void> toggleShelf(String id);

  /// Most played: the last [days] days (0 = always), counted by [by].
  Future<void> setChart({int? days, NgMusicChartBy? by});
}

/// One album page (`mus-05`).
@immutable
class NgAlbumData {
  const NgAlbumData({
    required this.album,
    this.tracks = const [],
    this.loading = false,
    this.failed = false,
    this.format,
  });

  final MediaItem album;
  final List<MediaItem> tracks;
  final bool loading;
  final bool failed;

  /// "FLAC · 1,411 kbps" from the first track's file, when the server says.
  final String? format;

  int get totalMs => tracks.fold(0, (sum, t) => sum + (t.durationMs ?? 0));
}

/// Where the album's download stands.
enum NgAlbumDownloadState { none, queueing, queued, downloading, done, partial, hidden }

abstract interface class NgAlbumSource implements Listenable {
  NgAlbumData get data;

  /// The track that is playing now (its global key), or null.
  String? get playingKey;
  bool get isPlaying;
  NgAlbumDownloadState get download;

  /// 0..1 while it downloads.
  double? get downloadFraction;
  Future<void> load();
}

/// One artist page (`mus-04`).
@immutable
class NgArtistData {
  const NgArtistData({
    required this.artist,
    this.groups = const [],
    this.mostPlayed = const [],
    this.loading = false,
    this.failed = false,
  });

  final MediaItem artist;

  /// Discography sections, newest first: (title, albums).
  final List<NgArtistGroup> groups;

  /// The artist's tracks played most on this profile.
  final List<MediaItem> mostPlayed;
  final bool loading;
  final bool failed;

  int get albumCount => groups.fold(0, (sum, g) => sum + g.albums.length);
}

@immutable
class NgArtistGroup {
  const NgArtistGroup({required this.id, required this.title, required this.albums});

  final String id;
  final String title;
  final List<MediaItem> albums;
}

abstract interface class NgArtistSource implements Listenable {
  NgArtistData get data;
  Future<void> load();
}
