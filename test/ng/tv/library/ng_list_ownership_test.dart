import 'package:plezy/media/media_hub.dart';
import 'package:plezy/ng/tv/home/ng_home_view_all.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/ng/core/library/ng_library_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_backend.dart';

import 'package:plezy/media/media_playlist.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/ng/core/detail/ng_list_app_source.dart';
import 'package:plezy/ng/core/detail/ng_list_controller.dart';

import 'package:plezy/providers/multi_server_provider.dart';
import 'package:plezy/utils/media_server_http_client.dart' show AbortController;
import 'package:provider/provider.dart';
import '../../../test_helpers/media_items.dart';

class _Servers extends ChangeNotifier implements MultiServerProvider {
  final client = _Client();
  @override
  List<String> get onlineServerIds => ['B'];
  @override
  MediaServerClient? getClientForServer(ServerId id) => id == 'B' ? client : null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Client extends Fake implements MediaServerClient {
  final calls = <String>[];
  LibraryPage<MediaItem> _big(int start, int size) => LibraryPage(
    items: [
      for (int i = start; i < start + size && i < 2001; i++) testMediaItem(id: '$i', title: 'Item $i', serverId: 'B'),
    ],
    totalCount: 2001,
    offset: start,
  );
  @override
  Future<LibraryPage<MediaItem>> fetchPlaylistPage(String id, {int? start, int? size, AbortController? abort}) async =>
      _big(start!, size!);

  @override
  Future<LibraryPage<MediaItem>> fetchCollectionPage(
    String id, {
    int? start,
    int? size,
    AbortController? abort,
    String? libraryId,
    String? libraryTitle,
  }) async {
    if (id == 'big') return _big(start!, size!);
    calls.add('B list $id from $start');
    return LibraryPage(
      items: [testMediaItem(id: 'other', title: 'from server B', serverId: 'B')],
      totalCount: 1,
    );
  }

  @override
  Future<LibraryPage<MediaItem>> fetchCollectionsPage(
    String id, {
    int? start,
    int? size,
    AbortController? abort,
  }) async {
    calls.add('collection index $start $size');
    return LibraryPage(
      items: [
        for (var i = start!; i < start + size! && i < 231; i++)
          testMediaItem(id: i.toString(), title: 'Series $i', kind: MediaKind.collection, serverId: 'B'),
      ],
      totalCount: 231,
      offset: start,
    );
  }

  @override
  Future<LibraryPage<MediaPlaylist>> fetchPlaylistsPage({
    String playlistType = 'video',
    bool? smart,
    int? start,
    int? size,
    AbortController? abort,
  }) async {
    calls.add('playlist index $start $size');
    return LibraryPage(
      items: [
        for (var i = start!; i < start + size! && i < 231; i++)
          MediaPlaylist(
            id: i.toString(),
            title: 'List $i',
            playlistType: 'video',
            backend: MediaBackend.plex,
            serverId: 'B',
          ),
      ],
      totalCount: 231,
      offset: start,
    );
  }
}

class _HubClient extends Fake implements MediaServerClient {
  @override
  ServerId get serverId => ServerId('B');
  @override
  MediaBackend get backend => MediaBackend.jellyfin;
  final starts = <int>[];

  @override
  Future<LibraryPage<MediaItem>> fetchMoreHubItemsPage(
    String hubId, {
    int? start,
    int? size,
    AbortController? abort,
  }) async {
    starts.add(start!);
    return LibraryPage(
      items: [
        if (start == 0) ...[
          testMediaItem(id: 'other', serverId: 'B', libraryId: 'other'),
          testMediaItem(id: 'another-server', serverId: 'A', libraryId: 'films'),
          testMediaItem(id: 'scoped', serverId: 'B'),
        ] else
          testMediaItem(id: 'last', serverId: 'B', libraryId: 'films'),
      ],
      totalCount: 4,
      offset: start,
    );
  }
}

void main() {
  test('View all checks server and library and advances by the unfiltered page size', () async {
    final client = _HubClient();
    const hub = MediaHub(
      id: 'library.films.recent',
      title: 'Recent',
      type: 'movie',
      more: true,
      serverId: 'B',
      libraryId: 'films',
      items: [],
    );
    expect(NgHomeViewAll.pagerFor(hub.copyWith(serverId: 'A'), client), isNull);
    final pager = NgHomeViewAll.pagerFor(hub, client)!;
    final first = await pager.first();
    expect(first.items.single.id, 'scoped');
    expect(first.items.single.libraryId, 'films');
    expect(first.hasMore, isTrue);
    final next = await pager.next();
    expect(next.items.single.id, 'last');
    expect(next.hasMore, isFalse);
    expect(client.starts, [0, 3]);
  });

  test('indexes with 231', () async {
    final servers = _Servers();
    const lib = MediaLibrary(
      id: 'movies',
      title: 'Movies',
      backend: MediaBackend.plex,
      kind: MediaKind.movie,
      serverId: 'B',
    );
    final data = AppLibraryData(servers);
    final a = await data.collections(lib);
    final b = await data.playlists(lib);
    expect(a.length, 231);
    expect(b.length, 231);
    expect(a.last.id, '230');
    expect(b.last.id, '230');
    expect(servers.client.calls, containsAll(['collection index 200 200', 'playlist index 200 200']));
  });
  testWidgets('detail pages continue past 2,000 on the same server', (tester) async {
    final servers = _Servers();
    late BuildContext ctx;
    await tester.pumpWidget(
      ChangeNotifierProvider<MultiServerProvider>.value(
        value: servers,
        child: Builder(
          builder: (c) {
            ctx = c;
            return const SizedBox();
          },
        ),
      ),
    );
    for (final subject in [
      NgListSubject.collection(
        testMediaItem(id: 'big', title: 'Collection', serverId: 'B', kind: MediaKind.collection),
      ),
      NgListSubject.playlist(
        const MediaPlaylist(
          id: 'big',
          title: 'Queue',
          playlistType: 'video',
          backend: MediaBackend.plex,
          serverId: 'B',
        ),
      ),
    ]) {
      final controller = NgListController(subject: subject, source: AppListSource(ctx));
      await controller.load();
      expect(controller.count, 2001);
      expect(controller.items.length, 200);
      for (var i = 0; i < 10; i++) {
        await controller.loadMore();
      }
      expect(controller.items.last.id, '2000');
      expect(controller.hasMore, isFalse);
      controller.dispose();
    }
  });
  testWidgets('list owner missing', (tester) async {
    final servers = _Servers();
    late BuildContext ctx;
    await tester.pumpWidget(
      ChangeNotifierProvider<MultiServerProvider>.value(
        value: servers,
        child: Builder(
          builder: (c) {
            ctx = c;
            return const SizedBox();
          },
        ),
      ),
    );
    final subject = NgListSubject.collection(
      testMediaItem(id: '42', title: 'A collection', serverId: 'A', kind: MediaKind.collection),
    );
    final source = AppListSource(ctx);
    await expectLater(source.items(subject), throwsA(anything));
    await expectLater(source.play(subject, shuffle: false), throwsA(anything));
    expect(servers.client.calls, isEmpty);
  });
}
