import 'package:flutter/foundation.dart';

import '../../../media/media_item.dart';
import 'ng_music_model.dart';

/// The four library views of the Music tabs.
enum NgLibraryView { albums, artists, playlists, songs }

/// One entry of a library view: the card (albums, artists, playlists) and, for songs, the track itself.
@immutable
class NgLibraryEntry {
  const NgLibraryEntry({required this.card, this.track, this.menuItem});

  final NgMusicCard card;

  /// Songs: the track a row stands for.
  final MediaItem? track;

  /// What Keith's item menu is built for: a [MediaItem] or a playlist (null = no menu).
  final Object? menuItem;
}

/// Pages of one music library, loaded as the list scrolls. Keith's client does the loading.
abstract interface class NgMusicLibrarySource implements Listenable {
  NgLibraryView get view;

  /// False when there is no music library on any online server.
  bool get hasLibrary;
  bool get loading;
  bool get failed;

  /// The total (or the loaded count while the server gives no total).
  int get count;

  /// The A-Z filter (`#` for non-letters), null = everything.
  String? get letter;

  /// The names of the music libraries (more than one: More offers a switch) and the chosen index.
  List<String> get libraryNames;
  int get libraryIndex;

  /// The entry at [index], or null while its page is on the way (asking starts the load).
  NgLibraryEntry? entryAt(int index);

  Future<void> setView(NgLibraryView view);
  Future<void> setLetter(String? letter);
  Future<void> selectLibrary(int index);
  Future<void> reload();
}
