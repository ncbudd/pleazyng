import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../media/media_item.dart';
import '../../../navigation/profile_navigation_scope.dart';
import '../../../services/music/music_playback_service.dart';
import '../../../services/playback_coordinator.dart';
import '../../../services/settings_service.dart';
import '../../../services/theme_song_controller.dart';
import '../../../utils/provider_extensions.dart';
import '../../../media/ids.dart';

/// Plays the title's theme song while the page is the one on screen, as the existing detail screen does: only when
/// the "Play theme songs" setting is on, nothing else is playing (music, video), and the page is the visible route.
/// The setting's own volume applies. Wraps [child] without changing it.
class NgThemeSong extends StatefulWidget {
  const NgThemeSong({super.key, required this.item, required this.child});

  final MediaItem item;
  final Widget child;

  @override
  State<NgThemeSong> createState() => _NgThemeSongState();
}

class _NgThemeSongState extends State<NgThemeSong> with RouteAware {
  RouteObserver<PageRoute<dynamic>>? _observer;
  PageRoute<dynamic>? _route;
  AppLifecycleListener? _lifecycle;
  MusicPlaybackService? _music;
  VoidCallback? _unbindMusic;
  bool _visible = false;
  bool _requested = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onStateChange: (_) => _update());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final music = Provider.of<MusicPlaybackService?>(context, listen: false);
    if (!identical(music, _music)) {
      _unbindMusic?.call();
      _music = music;
      if (music != null) {
        music.addListener(_update);
        _unbindMusic = () => music.removeListener(_update);
      } else {
        _unbindMusic = null;
      }
    }
    final observer = ProfileNavigationScope.maybeOf(context)?.routeObserver;
    final route = ModalRoute.of(context);
    if (observer == null || route is! PageRoute<dynamic>) return;
    if (route == _route && observer == _observer) return;
    _observer?.unsubscribe(this);
    _route = route;
    _observer = observer;
    observer.subscribe(this, route);
  }

  void _update() {
    final settings = SettingsService.instanceOrNull;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    final allowed =
        _visible &&
        mounted &&
        (lifecycle == null || lifecycle == AppLifecycleState.resumed || lifecycle == AppLifecycleState.inactive) &&
        (settings?.read(SettingsService.themeSongsEnabled) ?? false) &&
        _music?.currentTrack == null &&
        !PlaybackCoordinator.instance.hasVideoSession;
    if (!allowed) {
      _release(immediate: true);
      return;
    }
    if (_requested) return;
    final client = context.tryGetMediaClientForServer(serverIdOrNull(widget.item.serverId));
    if (client == null) return;
    _requested = true;
    final item = widget.item;
    unawaited(
      ThemeSongController.instance.request(
        this,
        resolveUrl: () => client.getThemeSongUrl(item),
        volume: settings!.read(SettingsService.themeSongVolume),
      ),
    );
  }

  void _release({bool immediate = false}) {
    _requested = false;
    ThemeSongController.instance.release(this, immediate: immediate);
  }

  @override
  void didPush() {
    _visible = true;
    _update();
  }

  @override
  void didPushNext() {
    _visible = false;
    _release();
  }

  @override
  void didPopNext() {
    _visible = true;
    _update();
  }

  @override
  void didPop() {
    _visible = false;
    _release();
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    _unbindMusic?.call();
    _observer?.unsubscribe(this);
    if (_requested) _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
