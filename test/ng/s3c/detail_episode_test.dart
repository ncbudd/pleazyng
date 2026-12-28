import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_role.dart';
import 'package:plezy/ng/core/detail/ng_episode_controller.dart';
import 'package:plezy/ng/tv/detail/ng_episode_page.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_page.dart';
import 'package:plezy/services/settings_service.dart';

import '../../test_helpers/prefs.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import 'detail_fixtures.dart';
import 's3c_board.dart';

/// Episode 4 of the show board with a 4K and a 1080p copy (det-02).
MediaItem _episodeWithTwoCopies(MediaItem plain) => plain.copyWith(
  mediaVersions: [
    boardVersion(
      id: 'ep-4k',
      height: 2160,
      videoCodec: 'hevc',
      audioCodec: 'eac3',
      channels: 6,
      audioTitle: 'Atmos',
      dolbyVision: true,
      hdr: true,
    ),
    boardVersion(id: 'ep-hd', height: 1080, videoCodec: 'h264', audioCodec: 'ac3', channels: 6),
  ],
);

Future<({FakeDetailActions actions, NgEpisodeController controller})> _pumpEpisode(
  WidgetTester tester, {
  Size canvas = boardCanvas,
  bool golden = false,
  bool twoCopies = true,
  String? serverName,
  bool cast = false,
}) async {
  final fixture = showBoard();
  final season = fixture.source.seasonsList[1];
  final all = fixture.source.episodesBySeason['ted-s2']!;
  var episode = twoCopies ? _episodeWithTwoCopies(all[3]) : all[3];
  if (serverName != null) episode = episode.copyWith(serverName: serverName);
  if (cast) {
    episode = episode.copyWith(
      roles: [
        MediaRole(id: 'g1', tag: 'Guest Actor One', role: 'The Barber'),
        MediaRole(id: 'g2', tag: 'Guest Actor Two', role: 'The Fan'),
      ],
    );
  }
  final source = FakeDetailSource(
    seasonsList: fixture.source.seasonsList,
    episodesBySeason: {'ted-s2': all},
    fulls: {episode.id: episode},
    parents: {episode.id: season, season.id: fixture.item},
  );
  final actions = FakeDetailActions()..tracksLine = 'English · Off';
  NgClock.debugNow = () => DateTime(2026, 12, 10, 20, 57);
  addTearDown(() => NgClock.debugNow = null);
  await BoardArt.prepare(
    tester,
    [episode.thumbPath, fixture.item.artPath, for (final e in all) e.thumbPath],
    frosts: [episode.thumbPath!],
  );
  final controller = NgEpisodeController(item: episode, source: source);
  addTearDown(controller.dispose);
  await tester.runAsync(controller.load);
  await pumpCanvas(
    tester,
    NgEpisodePage(controller: controller, actions: actions),
    canvas: canvas,
    golden: golden,
  );
  await tester.pump();
  await settleArt(tester);
  return (actions: actions, controller: controller);
}

void main() {
  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await loadNgFonts();
  });

  group('episode page goldens (S3 det-02)', () {
    testWidgets('episode', (tester) async {
      await _pumpEpisode(tester, golden: true);
      await expectCanvas('s3c-episode');
    });

    testWidgets('episode-1200', (tester) async {
      await _pumpEpisode(tester, canvas: tvCanvas, golden: true);
      await expectCanvas('s3c-episode-1200');
    });
  });

  group('usability a58: the episode page is not a bare title over an empty page', () {
    testWidgets('the show logo stands where the title was, with the episode name under it', (tester) async {
      await _pumpEpisode(tester);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('ng-title-logo')), findsOneWidget);
      expect(find.byKey(const ValueKey('episode-name')), findsOneWidget);
      final logo = tester.getRect(find.byKey(const ValueKey('ng-title-logo')));
      final name = tester.getRect(find.byKey(const ValueKey('episode-name')));
      expect(name.top, greaterThanOrEqualTo(logo.bottom - 1), reason: 'the name sits under the logo');
    });

    testWidgets('on the TV canvas the guest cast row sits on the bottom edge', (tester) async {
      await _pumpEpisode(tester, canvas: tvCanvas, cast: true);
      expect(find.byKey(const ValueKey('cast')), findsOneWidget);
      expect(find.text('Guest Actor One'), findsOneWidget);
      final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
      expect(tester.getRect(find.byKey(const ValueKey('cast'))).bottom, greaterThan(screen.height - 40));
      // Down from the episode row reaches the cast.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 300));
      final focus = FocusManager.instance.primaryFocus;
      expect(focus, isNotNull);
    });

    testWidgets('without cast a tall canvas centres the block: no empty bottom half', (tester) async {
      await _pumpEpisode(tester, canvas: tvCanvas);
      expect(find.byKey(const ValueKey('cast')), findsNothing);
      final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
      final top = tester.getRect(find.byKey(const ValueKey('title'))).top;
      final more = tester.getRect(find.byKey(const ValueKey('more')));
      final content = more.bottom - top;
      final spareTop = top;
      final spareBottom = screen.height - more.bottom;
      expect(spareTop, greaterThan(40), reason: 'the block moved down');
      expect((spareBottom - spareTop).abs(), lessThan(content * .5));
    });

    testWidgets('on the 540 board nothing moved', (tester) async {
      await _pumpEpisode(tester);
      expect(tester.getRect(find.byKey(const ValueKey('title'))).top, 0);
    });
  });

  group('episode page behaviour', () {
    testWidgets('one Play tile per copy, named by resolution, 4K first', (tester) async {
      final r = await _pumpEpisode(tester);
      expect(r.controller.options.length, 2);
      expect(find.text('Play 4K'), findsOneWidget);
      expect(find.text('Play 1080p'), findsOneWidget);
      expect(find.text('Play'), findsNothing);
    });

    testWidgets('the episode server stays visible on each version', (tester) async {
      final r = await _pumpEpisode(tester, serverName: 'Living Room');
      expect(r.controller.options, hasLength(2));
      for (final option in r.controller.options) {
        final tile = find.byKey(ValueKey('ng-tile-${option.key}'));
        expect(find.descendant(of: tile, matching: find.textContaining('Living Room')), findsOneWidget);
      }
    });

    testWidgets('the Audio & subtitles pill is on the episode page and OK opens the chooser', (tester) async {
      final r = await _pumpEpisode(tester);
      expect(find.byKey(const ValueKey('ng-audio-subs')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ng-audio-subs')));
      await tester.pumpAndSettle();
      expect(r.actions.trackChoosers, 1);
    });

    testWidgets('OK plays the focused copy', (tester) async {
      final r = await _pumpEpisode(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 200));
      expect(r.actions.calls, isNotEmpty);
    });

    testWidgets('Hide spoilers on: an unwatched episode page shows no plot; off: it does', (tester) async {
      resetSharedPreferencesForTest();
      SettingsService.resetForTesting();
      await tester.runAsync(SettingsService.getInstance);
      addTearDown(SettingsService.resetForTesting);
      await _pumpEpisode(tester);
      expect(find.byKey(const ValueKey('synopsis')), findsOneWidget);
      await SettingsService.instance.write(SettingsService.hideSpoilers, true);
      await _pumpEpisode(tester);
      expect(find.byKey(const ValueKey('synopsis')), findsNothing);
    });

    testWidgets('shows the season and the other episodes of it', (tester) async {
      await _pumpEpisode(tester);
      expect(find.textContaining('Season 2'), findsWidgets);
      expect(find.textContaining('Rainbow'), findsWidgets);
    });
  });
}
