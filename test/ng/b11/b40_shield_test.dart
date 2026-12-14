import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/tv/detail/ng_movie_page.dart' show NgMovieLayout;
import 'package:plezy/ng/tv/detail/ng_detail_route.dart';
import 'package:plezy/ng/tv/home/ng_hero_band.dart';
import 'package:plezy/ng/tv/kit/ng_row_hold.dart';
import 'package:plezy/ng/tv/player/ng_player_scrim.dart';

import '../../test_helpers/media_items.dart';
import '../kit/kit_board.dart' show loadNgFonts;
import '../s3c/detail_fixtures.dart';
import '../s3c/s3c_board.dart';

/// Shield pass a59 (B40): the hero swaps whole, the player scrims always show, strips cut at the page margin.
void main() {
  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await loadNgFonts();
  });

  group('5: a hero is never the logo without its meta and synopsis', () {
    MediaItem bare(String id) =>
        testMediaItem(id: id, kind: MediaKind.show, title: 'Show $id', clearLogoPath: '/logo/$id', serverId: 's1');
    MediaItem full(MediaItem b) => b.copyWith(summary: 'A synopsis.', year: 2024, contentRating: 'TV-PG');

    test('a followed card with a logo but no synopsis waits for its full item, then shows all at once', () async {
      final follow = NgHeroFollow();
      final gate = Completer<MediaItem?>();
      follow.resolveLogo = (item) => gate.future;
      final item = bare('a');
      follow.markNavigated();
      follow.follow(item, [item], 0);
      await Future<void>.delayed(const Duration(milliseconds: 450));
      expect(follow.item, isNull, reason: 'the old hero stays while the full item is looked up');
      gate.complete(full(item));
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(follow.item, isNotNull);
      expect(follow.item!.summary, 'A synopsis.');
      expect(follow.item!.year, 2024);
      expect(follow.item!.clearLogoPath, '/logo/a');
      follow.dispose();
    });

    test('a lookup that never answers gives up after logoWait and shows what the card has', () async {
      final follow = NgHeroFollow();
      follow.resolveLogo = (item) => Completer<MediaItem?>().future;
      final item = bare('b');
      follow.markNavigated();
      follow.follow(item, [item], 0);
      await Future<void>.delayed(
        const Duration(milliseconds: 350) + NgHeroFollow.logoWait + const Duration(milliseconds: 100),
      );
      expect(follow.item?.globalKey, item.globalKey);
      follow.dispose();
    });

    test('the page\'s own first card is not ready until looked up; prime tells listeners', () async {
      final follow = NgHeroFollow();
      final item = bare('c');
      follow.resolveLogo = (i) async => full(i);
      expect(follow.isReady(item), isFalse);
      var told = 0;
      follow.addListener(() => told++);
      follow.prime(item);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(follow.isReady(item), isTrue);
      expect(told, greaterThan(0));
      expect(follow.enrich(item).summary, 'A synopsis.');
      follow.dispose();
    });

    test('a complete card needs no lookup', () {
      final follow = NgHeroFollow()..resolveLogo = (i) async => null;
      expect(follow.isReady(full(bare('d'))), isTrue);
      follow.dispose();
    });
  });

  group('3: the player scrims', () {
    testWidgets('a plain gradient shows until the dithered bitmap is ready, so controls never sit on bare video', (
      tester,
    ) async {
      NgFadeScrim.debugSynchronous = false;
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(width: 300, height: 200, child: NgFadeScrim(strength: .88, fromTop: false)),
        ),
      );
      final fallback = find.byKey(const ValueKey('ng-scrim-fallback'));
      expect(fallback, findsOneWidget);
      final deco = tester.widget<DecoratedBox>(fallback).decoration as BoxDecoration;
      final g = deco.gradient! as LinearGradient;
      // The bottom scrim is strongest at the bottom edge and clear at its top.
      expect(g.begin, Alignment.bottomCenter);
      expect(g.colors.first.a, closeTo(.88, .01));
      expect(g.colors.last.a, 0);
    });
  });

  group('6: detail strips cut at the page margin', () {
    testWidgets('the show page strips sit in a clip that starts at the page margin, not at the screen edge', (
      tester,
    ) async {
      final f = showBoard();
      await BoardArt.prepare(tester, [f.item.artPath, f.item.clearLogoPath], frosts: [f.item.artPath!]);
      await pumpCanvas(
        tester,
        NgDetailPage(item: f.item, source: f.source, actions: FakeDetailActions()),
        canvas: tvCanvas,
      );
      await tester.pump();
      await settleArt(tester);
      final clips = find.byWidgetPredicate((w) => w is ClipRect && w.clipper is NgLeadClip);
      expect(clips, findsWidgets);
      for (final c in tester.widgetList<ClipRect>(clips)) {
        expect((c.clipper! as NgLeadClip).left, NgMovieLayout.left - 8);
      }
      final clip = (tester.widget<ClipRect>(clips.first).clipper! as NgLeadClip).getClip(const Size(1200, 300));
      expect(clip.left, 84);
      expect(clip.right, greaterThan(1200), reason: 'room for the focus glow on the right');
    });
  });
}
