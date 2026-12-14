import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../media/media_item.dart';
import '../../../navigation/ui_hooks.dart';
import '../../../services/music/music_playback_service.dart';
import 'ng_album_page.dart';
import 'ng_album_source.dart';
import 'ng_artist_page.dart';
import 'ng_artist_source.dart';
import 'ng_music_home.dart';
import 'ng_player_actions.dart';
import 'ng_player_page.dart';
import 'ng_player_source.dart';

/// The Music pages the new TV UI draws: home, album and artist.
const MusicScreenHooks ngMusicScreens = MusicScreenHooks(
  home: _home,
  album: _album,
  artist: _artist,
  nowPlaying: _nowPlaying,
);

Widget? _home(BuildContext context) => const NgMusicHomeScreen();

Widget? _nowPlaying(BuildContext context) => const NgPlayerRoute();

Widget? _album(BuildContext context, MediaItem album, bool isOffline) =>
    NgAlbumRoute(album: album, isOffline: isOffline);

Widget? _artist(BuildContext context, MediaItem artist) => NgArtistRoute(artist: artist);

/// Owns the artist source for as long as the route lives.
class NgArtistRoute extends StatefulWidget {
  const NgArtistRoute({super.key, required this.artist});

  final MediaItem artist;

  @override
  State<NgArtistRoute> createState() => _NgArtistRouteState();
}

class _NgArtistRouteState extends State<NgArtistRoute> {
  late final AppNgArtistSource _source = AppNgArtistSource(context, widget.artist);

  @override
  void dispose() {
    _source.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => NgArtistPage(source: _source, actions: const AppNgArtistActions());
}

/// Owns the album source for as long as the route lives (a route builder may run again on a rebuild).
class NgAlbumRoute extends StatefulWidget {
  const NgAlbumRoute({super.key, required this.album, required this.isOffline});

  final MediaItem album;
  final bool isOffline;

  @override
  State<NgAlbumRoute> createState() => _NgAlbumRouteState();
}

class _NgAlbumRouteState extends State<NgAlbumRoute> {
  late final AppNgAlbumSource _source = AppNgAlbumSource.of(context, widget.album, offline: widget.isOffline);

  @override
  void dispose() {
    _source.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      NgAlbumPage(source: _source, actions: const AppNgAlbumActions(), isOffline: widget.isOffline);
}

/// Owns the player source for as long as the route lives.
class NgPlayerRoute extends StatefulWidget {
  const NgPlayerRoute({super.key});

  @override
  State<NgPlayerRoute> createState() => _NgPlayerRouteState();
}

class _NgPlayerRouteState extends State<NgPlayerRoute> {
  late final AppNgPlayerSource _source = AppNgPlayerSource.of(context);

  @override
  void dispose() {
    _source.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      NgPlayerPage(source: _source, actions: AppNgPlayerActions(context.read<MusicPlaybackService>()));
}
