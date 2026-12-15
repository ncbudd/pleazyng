import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../focus/navigator_back_handler.dart';
import '../profiles/active_profile_provider.dart';
import '../providers/hidden_libraries_provider.dart';
import '../providers/libraries_provider.dart';
import '../providers/multi_server_provider.dart';
import '../screens/music/music_home_screen.dart';
import '../screens/settings/apple_music_connector_screen.dart';
import '../screens/sources/source_player_screen.dart';
import '../screens/sources/sources_screen.dart';
import '../services/music/music_car_host.dart';
import '../services/music/apple_music_playback_service.dart';
import '../utils/app_logger.dart';
import '../widgets/music/mini_player.dart';
import '../widgets/music/apple_music_mini_player_overlay.dart';
import 'profile_navigation_scope.dart';

/// The parked setup/music surface for the host-rendered AAOS distribution.
/// No video restoration, game workspace, TV shell or video overlay is mounted.
class AutomotiveMusicNavigator extends StatefulWidget {
  const AutomotiveMusicNavigator({super.key, this.initialContent, this.onInitialContentOpened});

  final WidgetBuilder? initialContent;
  final VoidCallback? onInitialContentOpened;

  @override
  State<AutomotiveMusicNavigator> createState() => _AutomotiveMusicNavigatorState();
}

class _AutomotiveMusicNavigatorState extends State<AutomotiveMusicNavigator> {
  final _navigator = GlobalKey<NavigatorState>();
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  final _routes = RouteObserver<PageRoute<dynamic>>();
  final _musicRoutes = MusicUiRouteObserver();
  final _insets = MiniPlayerInsetController();

  @override
  void initState() {
    super.initState();
    profileNavigationRegistry.attachNavigator(_navigator);
    profileNavigationRegistry.attachMainScaffoldMessenger(_messenger);
    AppleMusicPlaybackService.instance.bindProfile(context.read<ActiveProfileProvider>());
    // MainScreen normally primes this provider. The audio shell bypasses that
    // screen, including on a cold headless MediaBrowserService launch.
    final libraries = context.read<LibrariesProvider>();
    libraries.initialize(context.read<MultiServerProvider>().aggregationService);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        () async {
          await context.read<HiddenLibrariesProvider>().ensureInitialized();
          if (mounted) await libraries.loadLibraries();
        }().catchError((Object error, StackTrace stack) {
          appLogger.w('Automotive music libraries could not be refreshed', error: error, stackTrace: stack);
        }),
      );
    });
  }

  @override
  void dispose() {
    profileNavigationRegistry.detachNavigator(_navigator);
    profileNavigationRegistry.detachMainScaffoldMessenger(_messenger);
    unawaited(AppleMusicPlaybackService.instance.stop());
    _musicRoutes.suppress.dispose();
    _insets.dispose();
    super.dispose();
  }

  Route<void> _homeRoute(RouteSettings settings) => MaterialPageRoute<void>(
    settings: settings,
    builder: (_) => MusicHomeScreen(
      onOpenSources: () =>
          _navigator.currentState?.push(MaterialPageRoute<void>(builder: (_) => const SourcesScreen())),
    ),
  );

  @override
  Widget build(BuildContext context) => ProfileNavigationScope(
    navigatorKey: _navigator,
    routeObserver: _routes,
    mainScaffoldMessengerKey: _messenger,
    child: MultiProvider(
      providers: [
        Provider<MusicUiRouteObserver>.value(value: _musicRoutes),
        ChangeNotifierProvider<MiniPlayerInsetController>.value(value: _insets),
      ],
      child: MusicCarHost(
        navigatorKey: _navigator,
        child: PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) unawaited(_navigator.currentState?.maybePop());
          },
          child: NavigatorBackHandler(
            navigatorKey: _navigator,
            child: ScaffoldMessenger(
              key: _messenger,
              child: Stack(
                children: [
                  Navigator(
                    key: _navigator,
                    observers: [_routes, _musicRoutes],
                    onGenerateRoute: _homeRoute,
                    onGenerateInitialRoutes: (_, _) {
                      final content = widget.initialContent;
                      if (content != null) widget.onInitialContentOpened?.call();
                      return [
                        _homeRoute(const RouteSettings(name: Navigator.defaultRouteName)),
                        if (content != null) MaterialPageRoute<void>(builder: content),
                      ];
                    },
                  ),
                  Positioned.fill(
                    child: ListenableBuilder(
                      listenable: AppleMusicPlaybackService.instance,
                      builder: (_, _) => AppleMusicPlaybackService.instance.current == null
                          ? const MusicMiniPlayerOverlay()
                          : const SizedBox.shrink(),
                    ),
                  ),
                  Positioned.fill(
                    child: AppleMusicMiniPlayerOverlay(
                      onOpen: () => _navigator.currentState?.push(
                        MaterialPageRoute<void>(
                          builder: (_) => AppleMusicConnectorScreen(client: AppleMusicPlaybackService.instance.client),
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: SourceMiniPlayer(
                      onOpen: () => _navigator.currentState?.push(
                        MaterialPageRoute<void>(
                          settings: const RouteSettings(name: 'source-player'),
                          builder: (_) => const SourcePlayerScreen(),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
