import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../media/catalog_item_ref.dart';
import '../media/media_item.dart';
import '../media/media_kind.dart';
import '../models/catalog/catalog_item.dart';
import '../profiles/profile.dart';
import '../utils/serial_future_queue.dart';
import 'settings_service.dart';

/// Newest first, scoped like the rest of the profile's preferences. Only store
/// the fields needed to paint and resolve a card. In particular, media payloads,
/// stream URLs, credentials, provider links and playback state stay out.
class LocalWatchlist {
  LocalWatchlist(this.profileId, this.settings) {
    if (profileId.isEmpty) throw ArgumentError.value(profileId, 'profileId');
  }

  final String profileId;
  final SettingsService settings;
  static final _writes = SerialFutureQueue();

  late final _pref = JsonPref<Map<String, MediaItem>>(
    profileScopedPrefsKey(profileId, 'watchlist_v1'),
    defaultValue: const {},
    encode: (items) => jsonEncode([for (final item in items.values) _snapshot(item).toJson()]),
    decode: (data) => decode(data),
  );

  ValueListenable<Map<String, MediaItem>> get entries => settings.listenable(_pref);

  static String? keyOf(MediaItem item) {
    if (item.kind != MediaKind.movie && item.kind != MediaKind.show) return null;
    final catalog = item.catalogItem;
    if (catalog != null) {
      final key = catalog.ids.entryKey ?? catalog.sourceItemId;
      if (key == null || key.isEmpty) return null;
      return jsonEncode(['catalog', catalog.source.name, catalog.sourceInstallationId, item.kind.id, key]);
    }
    if (item.id.isEmpty || (item.serverId ?? '').isEmpty) return null;
    return jsonEncode([item.backend.name, item.serverId, item.kind.id, item.id]);
  }

  static String? _poster(String? value, {required bool catalog}) {
    if (value == null || value.isEmpty) return null;
    final uri = Uri.tryParse(value);
    if (uri == null || uri.hasQuery || uri.hasFragment || uri.userInfo.isNotEmpty) return null;
    if (catalog) return uri.scheme == 'https' && uri.host.isNotEmpty ? value : null;
    return !uri.hasScheme && !uri.hasAuthority && value.startsWith('/') ? value : null;
  }

  static MediaItem _snapshot(MediaItem item) {
    final catalog = item.catalogItem;
    if (catalog != null) {
      return CatalogItem(
        source: catalog.source,
        sourceInstallationId: catalog.sourceInstallationId,
        sourceItemId: catalog.sourceItemId,
        kind: catalog.kind,
        ids: catalog.ids,
        season: catalog.season,
        title: catalog.title,
        year: catalog.year,
        certification: catalog.certification,
        posterUrl: _poster(catalog.posterUrl, catalog: true),
      ).toMediaItem();
    }
    return MediaItem(
      id: item.id,
      backend: item.backend,
      kind: item.kind,
      title: item.displayTitle,
      year: item.year,
      contentRating: item.contentRating,
      serverId: item.serverId,
      serverName: item.serverName,
      libraryId: item.libraryId,
      thumbPath: _poster(item.thumbPath, catalog: false),
    );
  }

  @visibleForTesting
  static Map<String, MediaItem> decode(Object? data) {
    final items = <String, MediaItem>{};
    if (data is List) {
      for (final row in data) {
        try {
          final item = _snapshot(MediaItem.fromJson((row as Map).cast<String, dynamic>()));
          final key = keyOf(item);
          if (key != null) items.putIfAbsent(key, () => item);
        } catch (_) {
          // A malformed or unsupported provider entry must not hide the rest.
        }
      }
    }
    return Map.unmodifiable(items);
  }

  bool contains(MediaItem item) => entries.value.containsKey(keyOf(item));

  /// Idempotent intent, serialized across separate pages and menus. Recheck
  /// the profile after waiting, before reading or writing the profile's list.
  Future<bool> setSaved(MediaItem item, {required bool saved, required bool Function() current}) =>
      _writes.run(() async {
        final key = keyOf(item);
        if (key == null || !current()) return false;
        final previous = entries.value;
        if (previous.containsKey(key) == saved) return false;
        final next = saved ? {key: item, ...previous} : ({...previous}..remove(key));
        await settings.write(_pref, next);
        return true;
      });
}
