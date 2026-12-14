import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/ng/core/library/library_tab_rule.dart';
import 'package:plezy/screens/libraries/libraries_screen.dart';

MediaLibrary _library({
  required String id,
  required String title,
  MediaKind kind = MediaKind.movie,
  bool isShared = false,
}) {
  return MediaLibrary(
    id: id,
    backend: MediaBackend.plex,
    title: title,
    kind: kind,
    isShared: isShared,
    serverId: ServerId('server-a'),
    serverName: 'Server A',
  );
}

void main() {
  group('resolveLibraryEntryTab', () {
    test('sidebar opens on Recommended even when saved and previous tabs are genres', () {
      final movies = _library(id: '1', title: 'Movies');

      final tab = resolveLibraryEntryTab(
        entry: NgLibraryEntry.rail,
        visibleTabs: visibleLibraryTabs(movies),
        savedTab: LibraryTabType.genres,
        rememberedTab: LibraryTabType.genres,
      );

      expect(tab, LibraryTabType.recommended);
    });

    test('shared library from the rail opens browse', () {
      final shared = _library(id: '2', title: 'Shared', isShared: true);

      final tab = resolveLibraryEntryTab(
        entry: NgLibraryEntry.rail,
        visibleTabs: visibleLibraryTabs(shared),
        savedTab: LibraryTabType.playlists,
        rememberedTab: LibraryTabType.playlists,
      );

      expect(tab, LibraryTabType.browse);
    });

    test('Back restores rememberedTab when visible', () {
      final movies = _library(id: '1', title: 'Movies');

      final tab = resolveLibraryEntryTab(
        entry: NgLibraryEntry.back,
        visibleTabs: visibleLibraryTabs(movies),
        rememberedTab: LibraryTabType.collections,
        savedTab: LibraryTabType.genres,
      );

      expect(tab, LibraryTabType.collections);
    });

    test('Back falls back to first visible tab when rememberedTab is not visible', () {
      final shared = _library(id: '2', title: 'Shared', isShared: true);

      final tab = resolveLibraryEntryTab(
        entry: NgLibraryEntry.back,
        visibleTabs: visibleLibraryTabs(shared),
        rememberedTab: LibraryTabType.genres,
        savedTab: LibraryTabType.playlists,
      );

      expect(tab, LibraryTabType.browse);
    });

    test('other entry uses savedTab when visible and falls back to first otherwise', () {
      final movies = _library(id: '1', title: 'Movies');
      final music = _library(id: '3', title: 'Music', kind: MediaKind.artist);

      expect(
        resolveLibraryEntryTab(
          entry: NgLibraryEntry.other,
          visibleTabs: visibleLibraryTabs(movies),
          savedTab: LibraryTabType.genres,
          rememberedTab: LibraryTabType.collections,
        ),
        LibraryTabType.genres,
      );

      expect(
        resolveLibraryEntryTab(
          entry: NgLibraryEntry.other,
          visibleTabs: visibleLibraryTabs(music),
          savedTab: LibraryTabType.genres,
          rememberedTab: LibraryTabType.collections,
        ),
        LibraryTabType.recommended,
      );
    });
  });
}
