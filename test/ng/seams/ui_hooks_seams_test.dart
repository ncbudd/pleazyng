import 'package:plezy/ng/tv/kit/ng_capsule.dart';
import 'package:plezy/ng/tv/kit/ng_overlays.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/navigation/settings_shortcut.dart';
import 'package:plezy/navigation/navigation_tabs.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/ng_bootstrap.dart';
import 'package:plezy/ng/tv/theme/ng_canvas.dart';
import 'package:plezy/ng/tv/detail/ng_detail_route.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_hooks.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_routes.dart';
import 'package:plezy/ng/tv/player/ng_play_next_prompt.dart';
import 'package:plezy/ng/tv/player/ng_player_dialogs.dart';
import 'package:plezy/ng/tv/settings/ng_settings.dart';
import 'package:plezy/ng/tv/shell/ng_tv_shell.dart';
import 'package:plezy/providers/theme_provider.dart';
import 'package:plezy/screens/media_detail_screen.dart';
import 'package:plezy/screens/settings/settings_screen.dart';
import 'package:plezy/services/settings_service.dart' as settings;
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../../test_helpers/media_items.dart';

/// The page a detail route shows, without pumping it (the screen needs the whole provider graph).
Widget _detailPage(BuildContext context, PageRoute<bool> route) {
  if (route is MaterialPageRoute<bool>) return route.builder(context);
  if (route is PageRouteBuilder<bool>) {
    return route.pageBuilder(context, kAlwaysCompleteAnimation, kAlwaysDismissedAnimation);
  }
  throw StateError('unexpected detail route ${route.runtimeType}');
}

Future<BuildContext> _context(WidgetTester tester) async {
  late BuildContext captured;
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) {
          captured = context;
          return const SizedBox.shrink();
        },
      ),
    ),
  );
  return captured;
}

/// Simulates a TV device ([tv] true) or a phone ([tv] false); never the Linux test host's desktop.
Future<void> _forceTv(bool tv) async {
  await TvDetectionService.getInstance();
  TvDetectionService.setForceTVSync(tv);
  PlatformDetector.debugSetIsDesktopOSOverride(false);
  addTearDown(() {
    TvDetectionService.setForceTVSync(false);
    PlatformDetector.debugSetIsDesktopOSOverride(null);
  });
}

MonoPalette? _testPalette(MonoPalette? chosen) => MonoPalette.warm;

void main() {
  setUp(UiHooks.reset);
  tearDown(UiHooks.reset);

  test('nothing is installed by default', () {
    expect(UiHooks.tvShell, isNull);
    expect(UiHooks.detailRoute, isNull);
    expect(UiHooks.playerControls, isNull);
    expect(UiHooks.settingsScreen, isNull);
  });

  group('S1 profile shell', () {
    testWidgets('the TV shell keeps the destination requested by independent setup', (tester) async {
      await _forceTv(true);
      final context = await _context(tester);
      UiHooks.tvShell = buildNgTvShell;
      for (final id in [NavigationTabId.liveTv, NavigationTabId.games]) {
        final shell =
            UiHooks.buildTvShell(
                  context,
                  TvShellRequest(
                    isOfflineMode: false,
                    initialPromptHandled: true,
                    initialSourceLibrary: false,
                    initialTab: id,
                  ),
                )
                as NgTvShell;
        expect(shell.initialTab, id);
      }
    });

    testWidgets('with no hook there is no TV shell, so the profile navigator builds MainScreen', (tester) async {
      await _forceTv(true);
      final context = await _context(tester);
      expect(
        UiHooks.buildTvShell(
          context,
          const TvShellRequest(isOfflineMode: false, initialPromptHandled: false, initialSourceLibrary: false),
        ),
        isNull,
      );
    });

    testWidgets('an installed hook is used on TV and receives the session flags', (tester) async {
      await _forceTv(true);
      final context = await _context(tester);
      TvShellRequest? seen;
      UiHooks.tvShell = (context, request) {
        seen = request;
        return const Text('ng shell');
      };
      final shell = UiHooks.buildTvShell(
        context,
        const TvShellRequest(isOfflineMode: true, initialPromptHandled: true, initialSourceLibrary: true),
      );
      expect(shell, isA<Text>());
      expect(seen!.isOfflineMode, isTrue);
      expect(seen!.initialPromptHandled, isTrue);
      expect(seen!.initialSourceLibrary, isTrue);
    });

    testWidgets('desktop boots the Ng shell with native player and window coordinates', (tester) async {
      await _forceTv(false);
      PlatformDetector.debugSetIsDesktopOSOverride(true);
      final context = await _context(tester);
      expect(await ngBootstrap(fontWait: Duration.zero), isTrue);
      final shell =
          UiHooks.buildTvShell(
                context,
                const TvShellRequest(isOfflineMode: false, initialPromptHandled: true, initialSourceLibrary: false),
              )
              as NgCanvasScale;
      expect(shell.desktop, isTrue);
      expect(shell.child, isA<NgTvShell>());
      expect(UiHooks.catalogDetail, isNotNull);
      expect(UiHooks.tvScreens, isNull, reason: 'desktop keeps native dialogs and account screens');
      expect(UiHooks.playerControls, isNull);
      expect(UiHooks.appWrapper, isNull);
      await tester.pump(Duration.zero);
    });

    testWidgets('an installed hook is ignored on phones', (tester) async {
      await _forceTv(false);
      final context = await _context(tester);
      UiHooks.tvShell = (context, request) => const Text('ng shell');
      expect(
        UiHooks.buildTvShell(
          context,
          const TvShellRequest(isOfflineMode: false, initialPromptHandled: false, initialSourceLibrary: false),
        ),
        isNull,
      );
    });
  });

  group('S2 detail route', () {
    for (final tv in [false, true]) {
      testWidgets('with no hook the route shows MediaDetailScreen (tv: $tv)', (tester) async {
        await _forceTv(tv);
        final context = await _context(tester);
        final item = testMediaItem(title: 'A movie');
        final route = mediaDetailRoute(metadata: item, isOffline: true, initialSeasonIndex: 2);
        final page = _detailPage(context, route);
        expect(page, isA<MediaDetailScreen>());
        final screen = page as MediaDetailScreen;
        expect(screen.metadata, same(item));
        expect(screen.isOffline, isTrue);
        expect(screen.initialSeasonIndex, 2);
      });
    }

    test('an installed hook replaces the route and receives every argument', () {
      DetailRouteRequest? seen;
      final ours = MaterialPageRoute<bool>(builder: (_) => const Text('ng detail'));
      UiHooks.detailRoute = (request) {
        seen = request;
        return ours;
      };
      final item = testMediaItem();
      final route = mediaDetailRoute(
        metadata: item,
        isOffline: true,
        initialSeasonIndex: 1,
        initialSeasonId: 's1',
        initialEpisodeId: 'e3',
      );
      expect(route, same(ours));
      expect(seen!.metadata, same(item));
      expect(seen!.isOffline, isTrue);
      expect(seen!.initialSeasonIndex, 1);
      expect(seen!.initialSeasonId, 's1');
      expect(seen!.initialEpisodeId, 'e3');
    });

    testWidgets('a hook that returns null falls through to MediaDetailScreen', (tester) async {
      final context = await _context(tester);
      UiHooks.detailRoute = (request) => null;
      expect(_detailPage(context, mediaDetailRoute(metadata: testMediaItem())), isA<MediaDetailScreen>());
    });
  });

  group('S3 player controls', () {
    testWidgets('with no hook the seam shows the default controls unchanged', (tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: PlayerControlsSeam(builder: (context) => const Text('default controls')),
        ),
      );
      expect(find.text('default controls'), findsOneWidget);
    });

    testWidgets('an installed hook gets the default controls and may wrap or replace them', (tester) async {
      Widget? given;
      UiHooks.playerControls = (context, defaults) {
        given = defaults;
        return Column(children: [const Text('ng osd'), defaults]);
      };
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: PlayerControlsSeam(builder: (context) => const Text('default controls')),
        ),
      );
      expect(given, isA<Text>());
      expect(find.text('ng osd'), findsOneWidget);
      expect(find.text('default controls'), findsOneWidget);
    });
  });

  group('S4 settings', () {
    testWidgets('with no hook the settings route shows SettingsScreen under the settings route name', (tester) async {
      final context = await _context(tester);
      final route = buildSettingsRoute();
      expect(route.settings.name, kSettingsRouteName);
      expect(route.builder(context), isA<SettingsScreen>());
    });

    testWidgets('an installed hook replaces the screen but keeps the route name', (tester) async {
      final context = await _context(tester);
      UiHooks.settingsScreen = (context, {key}) => const Text('ng settings');
      final route = buildSettingsRoute();
      expect(route.settings.name, kSettingsRouteName);
      expect(route.builder(context), isA<Text>());
    });
  });

  group('ngBootstrap', () {
    test('TV installs the shell without overriding the selected theme', () {
      expect(ngShippedHooks.tvShell, equals(buildNgTvShell));
      expect(ngShippedHooks.palette, isNull);
      expect(ngShippedHooks.detailRoute, equals(buildNgDetailRoute));
      expect(ngShippedHooks.playerControls, isNotNull);
      expect(ngShippedHooks.playNextPrompt, equals(ngPlayNextPromptBuilder));
      expect(ngShippedHooks.stillWatchingPrompt, equals(ngStillWatchingPromptBuilder));
      expect(ngShippedHooks.missingEpisodeDialog, equals(ngMissingEpisodeDialogBuilder));
      expect(ngShippedHooks.prePlayTracks, equals(ngPrePlayTracksBuilder));
      expect(ngShippedHooks.settingsScreen, equals(buildNgSettings));
      expect(ngShippedHooks.tvAuthFrame, equals(buildS3TvAuthFrame));
      expect(ngShippedHooks.tvAuthChoices, equals(buildS3TvAuthChoices));
      expect(ngShippedHooks.plexPinWait, equals(buildS3PlexPinWait));
      expect(ngShippedHooks.pinEntry, equals(buildS3PinEntry));
      expect(ngShippedHooks.tvScreens, same(ngTvScreens));
      expect(ngShippedHooks.tvSettings, same(ngTvSettings));
    });

    test('installs nothing on TV when the set is empty', () async {
      await _forceTv(true);
      expect(await ngBootstrap(hooks: NgHookSet.none), isFalse);
      expect(UiHooks.tvShell, isNull);
      expect(UiHooks.detailRoute, isNull);
      expect(UiHooks.playerControls, isNull);
      expect(UiHooks.settingsScreen, isNull);
    });

    test('never installs off TV, even with builders', () async {
      await _forceTv(false);
      final hooks = NgHookSet(settingsScreen: (context, {key}) => const SizedBox.shrink());
      expect(await ngBootstrap(hooks: hooks), isFalse);
      expect(UiHooks.settingsScreen, isNull);
    });

    test('TV preserves system brightness, OLED, dark and light palettes', () async {
      await _forceTv(false);
      expect(ngInstallLook(), isFalse);
      expect(ThemeProvider.resolve(settings.ThemeMode.oled, null, unlocked: true).palette, MonoPalette.oled);

      await _forceTv(true);
      expect(ngInstallLook(), isTrue);
      for (final mode in [
        settings.ThemeMode.system,
        settings.ThemeMode.light,
        settings.ThemeMode.dark,
        settings.ThemeMode.oled,
      ]) {
        final choice = ThemeProvider.resolve(mode, null, unlocked: true);
        expect(choice.palette, ThemeProvider.paletteFor(mode), reason: mode.name);
        expect(choice.mode, mode);
      }
      UiHooks.reset();
      expect(ThemeProvider.resolve(settings.ThemeMode.oled, null, unlocked: true).palette, MonoPalette.oled);
    });

    testWidgets('the TV backdrop, text and focus follow the applied theme', (tester) async {
      for (final palette in [
        MonoPalette.light,
        MonoPalette.dark,
        MonoPalette.oled,
        MonoPalette.ember,
        MonoPalette.glacier,
      ]) {
        late NgTokens tokens;
        await tester.pumpWidget(
          Theme(
            data: monoTheme(palette),
            child: Builder(
              builder: (c) {
                tokens = NgTokens.of(c);
                return const Directionality(
                  textDirection: TextDirection.ltr,
                  child: NgSheetSurface(child: NgCapsule(height: 32, focused: true, child: SizedBox.shrink())),
                );
              },
            ),
          ),
        );
        expect(tokens.base, palette.bg);
        expect(tokens.textPrimary, palette.text);
        expect(tokens.focus.ring, palette.accent);
        final sheet = tester.widget<DecoratedBox>(find.byKey(const ValueKey('ng-sheet-surface')));
        final fill = (sheet.decoration as BoxDecoration).color!;
        expect(fill, tokens.panelSurface);
        final luminance = [
          Color.alphaBlend(fill, tokens.base).computeLuminance(),
          tokens.textPrimary.computeLuminance(),
        ]..sort();
        expect((luminance.last + 0.05) / (luminance.first + 0.05), greaterThanOrEqualTo(4.5));
        if (palette.brightness == Brightness.light) {
          final capsule = tester.widget<Container>(
            find.descendant(of: find.byType(NgCapsule), matching: find.byType(Container)),
          );
          final border = (capsule.foregroundDecoration! as BoxDecoration).border!;
          expect(border.top.color, palette.accent);
        }
      }
    });

    test('TV and native palettes share the bundled UI font', () {
      expect(monoTheme(MonoPalette.warm).textTheme.bodyMedium?.fontFamily, uiFontFamily);
      expect(monoTheme(MonoPalette.oled).textTheme.bodyMedium?.fontFamily, uiFontFamily);
    });

    test('installNgHooks puts each builder in its seam', () {
      Widget? shell(BuildContext c, TvShellRequest r) => null;
      PageRoute<bool>? detail(DetailRouteRequest r) => null;
      Widget? controls(BuildContext c, Widget d) => d;
      Widget? settingsScreen(BuildContext c, {Key? key}) => null;
      installNgHooks(
        NgHookSet(
          tvShell: shell,
          detailRoute: detail,
          playerControls: controls,
          settingsScreen: settingsScreen,
          palette: _testPalette,
          tvScreens: ngTvScreens,
          tvSettings: ngTvSettings,
        ),
      );
      expect(UiHooks.tvShell, equals(shell));
      expect(UiHooks.detailRoute, equals(detail));
      expect(UiHooks.playerControls, equals(controls));
      expect(UiHooks.settingsScreen, equals(settingsScreen));
      expect(UiHooks.palette, equals(_testPalette));
      expect(UiHooks.tvScreens, same(ngTvScreens));
      expect(UiHooks.tvSettings, same(ngTvSettings));
      installNgHooks(NgHookSet.none);
      expect(UiHooks.tvScreens, isNull);
      expect(UiHooks.tvSettings, isNull);
      expect(UiHooks.tvShell, isNull);
      expect(UiHooks.palette, isNull);
    });
  });
}
