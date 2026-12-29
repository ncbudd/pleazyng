import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/catalog_item_ref.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/models/catalog/catalog_item.dart';
import 'package:plezy/profiles/profile.dart';
import 'package:plezy/services/base_shared_preferences_service.dart';
import 'package:plezy/services/local_watchlist.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/storage_service.dart';

import '../test_helpers/prefs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SettingsService settings;
  late LocalWatchlist alice;
  setUp(() async {
    resetSharedPreferencesForTest();
    settings = await SettingsService.getInstance();
    alice = LocalWatchlist('alice', settings);
  });

  MediaItem library(String server, {MediaKind kind = MediaKind.movie, MediaBackend backend = MediaBackend.plex}) =>
      MediaItem(
        id: '42',
        backend: backend,
        kind: kind,
        serverId: server,
        title: 'Title $server',
        thumbPath: '/poster?token=private-token',
        raw: {'token': 'private-token'},
        summary: 'private-description',
      );

  test('serialized intent across screens preserves order, profile and server identity', () async {
    final otherView = LocalWatchlist('alice', settings);
    final items = [
      library('one'),
      library('two'),
      library('two', kind: MediaKind.show),
      library('two', backend: MediaBackend.emby),
      library('two', backend: MediaBackend.jellyfin),
    ];
    final results = await Future.wait([
      for (final item in items) alice.setSaved(item, saved: true, current: () => true),
      otherView.setSaved(items.first, saved: true, current: () => true),
      otherView.setSaved(items.last, saved: false, current: () => false),
    ]);
    expect(results, [true, true, true, true, true, false, false]);
    expect(otherView.entries.value.keys, items.reversed.map(LocalWatchlist.keyOf));
    expect(LocalWatchlist('bob', settings).entries.value, isEmpty);
    final raw = settings.readNullableString(profileScopedPrefsKey('alice', 'watchlist_v1'))!;
    expect(raw, isNot(contains('private-')));
    expect(LocalWatchlist.decode([null, {}, ...jsonDecode(raw) as List]).keys, otherView.entries.value.keys);
    await otherView.setSaved(items.first, saved: false, current: () => true);
    expect(alice.contains(items.first), isFalse);
    expect(alice.contains(items[1]), isTrue);
    expect(LocalWatchlist.keyOf(library('one', kind: MediaKind.episode)), isNull);
    expect(LocalWatchlist.keyOf(library('')), isNull);
  });

  test('catalog seasons survive a settings restart without retaining the provider payload', () async {
    for (final id in [31, 32]) {
      final title = CatalogItem(
        source: CatalogSourceId.mal,
        kind: MediaKind.show,
        title: 'Season $id',
        ids: CatalogItemIds(mal: id, tvdb: 1234),
        overview: 'private-overview',
        posterUrl: 'https://example.test/$id.jpg',
      );
      await alice.setSaved(title.toMediaItem(), saved: true, current: () => true);
    }
    SettingsService.resetForTesting();
    BaseSharedPreferencesService.resetForTesting();
    final restored = LocalWatchlist('alice', await SettingsService.getInstance());
    final items = restored.entries.value.values;
    expect(items.map((m) => m.catalogItem!.ids.mal), [32, 31]);
    expect(items.first.catalogItem!.overview, isNull);
    expect(items.first.thumbPath, 'https://example.test/32.jpg');
  });

  test('profile deletion and logout invalidate already bound lists', () async {
    final storage = await StorageService.getInstance();
    final bob = LocalWatchlist('bob', settings);
    for (final list in [alice, bob]) {
      await list.setSaved(library('one'), saved: true, current: () => true);
    }
    await storage.clearUserScopedPreferencesForProfile('alice');
    expect(alice.entries.value, isEmpty);
    expect(bob.entries.value, hasLength(1));
    await storage.clearAllUserScopedPreferences();
    expect(bob.entries.value, isEmpty);
  });
}
