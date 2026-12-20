import 'package:flutter/foundation.dart';

import '../../../media/media_item.dart';

/// Classification of a row displayed on the TV Home screen.
enum HomeRowKind {
  keepWatching,
  justAddedMovies,
  newEpisodes,
  justAddedShows,
  serverHub,
  discovery,
  becauseYouWatched,
  seasonal,
  genre,
  collections,
  topRated,
}

/// Card silhouette used to render items in a [HomeRow].
enum HomeCardShape {
  landscape,
  poster,

  /// A wide collection tile (268 x 86): blurred art, a poster, the name and a count.
  collection,
}

/// A single shelf row on the TV Home screen.
@immutable
class HomeRow {
  final String id;
  final HomeRowKind kind;
  final String title;
  final HomeCardShape shape;
  final List<MediaItem> items;

  /// Replaces the default minimum (collections show from 3 tiles).
  final int? minItemsOverride;

  /// Keep watching only: the global keys of the genuine on-deck entries. Cards the row borrowed to fill itself are
  /// not in it, so they open and offer their menu like any other card (no resume, no "Remove from Continue
  /// Watching"). Null means every card is genuine.
  final Set<String>? resumeKeys;

  const HomeRow({
    required this.id,
    required this.kind,
    required this.title,
    required this.shape,
    required this.items,
    this.minItemsOverride,
    this.resumeKeys,
  });

  /// True when [item] is a genuine Keep watching entry here, so OK resumes it and its menu can remove it.
  bool resumes(MediaItem item) => kind == HomeRowKind.keepWatching && (resumeKeys?.contains(item.globalKey) ?? true);

  /// Minimum item count required for this row to remain visible after de-duplication.
  int get minItems => minItemsOverride ?? (kind == HomeRowKind.keepWatching ? 1 : 6);

  /// Returns a copy of this row with updated [items] and/or [title].
  HomeRow copyWith({List<MediaItem>? items, String? title, Set<String>? resumeKeys}) {
    return HomeRow(
      id: id,
      kind: kind,
      title: title ?? this.title,
      shape: shape,
      items: items ?? this.items,
      minItemsOverride: minItemsOverride,
      resumeKeys: resumeKeys ?? this.resumeKeys,
    );
  }

  /// Serializes this row to JSON, stripping raw payloads from its items.
  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.name,
    'title': title,
    'shape': shape.name,
    if (minItemsOverride != null) 'minItems': minItemsOverride,
    if (resumeKeys != null) 'resumeKeys': [...resumeKeys!],
    'items': [for (final item in items) item.copyWith(raw: null).toJson()],
  };

  /// Restores a [HomeRow] from JSON, throwing [FormatException] on invalid shapes or unknown enum names.
  factory HomeRow.fromJson(Map<String, Object?> json) {
    final id = json['id'];
    final title = json['title'];
    final rawItems = json['items'];
    if (id is! String || title is! String || rawItems is! List) {
      throw const FormatException('Invalid HomeRow JSON');
    }

    final items = <MediaItem>[];
    for (final entry in rawItems) {
      if (entry is! Map) {
        throw const FormatException('Invalid MediaItem JSON in HomeRow');
      }
      items.add(MediaItem.fromJson(Map<String, dynamic>.from(entry)));
    }

    return HomeRow(
      id: id,
      kind: _parseEnum(HomeRowKind.values, json['kind'], 'kind'),
      title: title,
      shape: _parseEnum(HomeCardShape.values, json['shape'], 'shape'),
      items: items,
      minItemsOverride: json['minItems'] is int ? json['minItems'] as int : null,
      resumeKeys: json['resumeKeys'] is List ? {...(json['resumeKeys'] as List).whereType<String>()} : null,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! HomeRow) return false;
    if (id != other.id || kind != other.kind || title != other.title || shape != other.shape) {
      return false;
    }
    if (items.length != other.items.length || !setEquals(resumeKeys, other.resumeKeys)) return false;
    for (var i = 0; i < items.length; i++) {
      if (items[i].globalKey != other.items[i].globalKey) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(id, kind, title, shape, Object.hashAll(items.map((item) => item.globalKey)));

  static T _parseEnum<T extends Enum>(List<T> values, Object? raw, String field) {
    if (raw is! String) {
      throw FormatException('Expected string for $field', raw);
    }
    try {
      return values.byName(raw);
    } on ArgumentError {
      throw FormatException('Unknown $field: $raw', raw);
    }
  }
}

/// Caller-supplied localized titles for built-in Home rows.
@immutable
class HomeRowTitles {
  final String keepWatching;
  final String justAddedMovies;
  final String newEpisodes;
  final String justAddedShows;

  const HomeRowTitles({
    required this.keepWatching,
    required this.justAddedMovies,
    required this.newEpisodes,
    required this.justAddedShows,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HomeRowTitles &&
          keepWatching == other.keepWatching &&
          justAddedMovies == other.justAddedMovies &&
          newEpisodes == other.newEpisodes &&
          justAddedShows == other.justAddedShows;

  @override
  int get hashCode => Object.hash(keepWatching, justAddedMovies, newEpisodes, justAddedShows);
}
