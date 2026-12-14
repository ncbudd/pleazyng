import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/ng/tv/detail/ng_detail_parts.dart';
import 'package:plezy/ng/tv/detail/ng_detail_route.dart';
import 'package:plezy/ng/tv/detail/ng_movie_page.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_page.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import '../s3c/detail_fixtures.dart';
import '../s3c/s3c_board.dart';

/// Nick's Shield notes of 12-12 on the movie page: a title that is a logo is never text first (2), bigger cast photos
/// (3), the synopsis (7, 8), bigger logos (9), Right at a row's end holds (10), the focused lower row rests in the
/// middle (11).
const _long =
    'When an unexpected road rage incident puts his son in critical condition, an enraged father spirals down a '
    'dark path of emotional turmoil and vengeance. Nothing he does will undo it, and nobody he asks will stop him, '
    'and the road ahead is long, wet and full of people who would rather he went home and let the police do it.';

Future<void> _pump(WidgetTester tester, ({MediaItem item, FakeDetailSource source}) f, {Size canvas = tvCanvas}) async {
  NgClock.debugNow = () => DateTime(2026, 12, 10, 20, 51);
  addTearDown(() => NgClock.debugNow = null);
  await BoardArt.prepare(
    tester,
    [
      f.item.artPath,
      f.item.clearLogoPath,
      for (final r in [...?f.item.roles, ...?f.item.directorRoles]) r.thumbPath,
      for (final r in f.source.relatedList) r.thumbPath,
    ],
    frosts: [?f.item.artPath],
  );
  await pumpCanvas(
    tester,
    NgDetailPage(item: f.item, source: f.source, actions: FakeDetailActions()),
    canvas: canvas,
  );
  await tester.pump();
  await settleArt(tester);
}

({MediaItem item, FakeDetailSource source}) _movie({String? summary, bool logo = true}) {
  final base = movieSingle();
  return (
    item: base.item.copyWith(summary: summary ?? base.item.summary, clearLogoPath: logo ? base.item.clearLogoPath : ''),
    source: base.source,
  );
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key, {int times = 1}) async {
  for (var i = 0; i < times; i++) {
    await tester.sendKeyEvent(key);
    await tester.pump(const Duration(milliseconds: 400));
  }
}

void main() {
  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await loadNgFonts();
  });

  group('2 and 9: the title is the logo, in a box 25 percent bigger', () {
    testWidgets('a movie whose metadata names a logo draws the logo and never the text title', (tester) async {
      await _pump(tester, _movie());
      expect(find.byKey(const ValueKey('ng-title-logo')), findsOneWidget);
      expect(find.byKey(const ValueKey('ng-title-text')), findsNothing);
      final box = tester.getSize(find.byKey(const ValueKey('ng-title-logo')));
      expect(box.width, lessThanOrEqualTo(490.5));
      expect(NgMovieLayout.logoBox, const Size(490, 80), reason: '375 x 60 before, +30% (owner 12-12)');
    });

    testWidgets('a movie with no logo shows the text title once the metadata is in', (tester) async {
      await _pump(tester, _movie(logo: false));
      expect(find.byKey(const ValueKey('ng-title-text')), findsOneWidget);
      expect(find.byKey(const ValueKey('ng-title-logo')), findsNothing);
    });
  });

  group('3: cast photos', () {
    test('bigger photos on a tighter pitch than the 52 dp on a 106 dp pitch it was', () {
      expect(NgPersonTile.photo, greaterThanOrEqualTo(60));
      expect(NgPersonTile.pitch - NgPersonTile.textWidth, lessThanOrEqualTo(8), reason: 'a 10 dp gap before');
    });

    testWidgets('the cast row draws 64 dp photos', (tester) async {
      await _pump(tester, _movie());
      final photo = tester.getSize(
        find.descendant(of: find.byKey(const ValueKey('cast')), matching: find.byType(NgPersonAvatar)).first,
      );
      expect(photo.width, NgPersonTile.photo);
    });
  });

  group('7 and 8: the synopsis', () {
    testWidgets('up to three lines, and the Play row sits 26 dp under the text', (tester) async {
      await _pump(tester, _movie(summary: _long));
      final text = tester.getRect(
        find.descendant(of: find.byKey(const ValueKey('synopsis')), matching: find.byType(Text)),
      );
      expect(text.height / 2, closeTo(54, 1));
      final tiles = tester.getRect(find.byKey(const ValueKey('tiles')));
      expect((tiles.top - text.bottom) / 2, greaterThanOrEqualTo(25));
    });

    testWidgets('Up from Play reaches the synopsis, OK opens the whole text, Back closes it', (tester) async {
      await _pump(tester, _movie(summary: _long));
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ng-movie-synopsis');
      await _key(tester, LogicalKeyboardKey.select);
      expect(find.byKey(const ValueKey('ng-synopsis-panel')), findsOneWidget);
      expect(find.textContaining('let the police do it.'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('ng-synopsis-panel')), findsNothing);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ng-movie-synopsis');
    });
  });

  group('10 and 11: rows hold at their ends; the focused row rests in the middle', () {
    testWidgets('Right at the end of More like this stays on the row', (tester) async {
      await _pump(tester, _movie());
      await _key(tester, LogicalKeyboardKey.arrowDown, times: 3);
      Widget? poster() => FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<NgRelatedPoster>();
      expect(poster(), isNotNull, reason: 'Down x3: the pills row, cast, then More like this');
      await _key(tester, LogicalKeyboardKey.arrowRight, times: 14);
      expect(poster(), isNotNull);
      final last = (poster()! as NgRelatedPoster).item.id;
      await _key(tester, LogicalKeyboardKey.arrowRight, times: 3);
      expect((poster()! as NgRelatedPoster).item.id, last);
    });

    testWidgets('each lower row rests with its title at the same place, the last one included', (tester) async {
      await _pump(tester, _movie());
      double titleY(String key) => tester.getTopLeft(find.byKey(ValueKey(key))).dy / 2;
      await _key(tester, LogicalKeyboardKey.arrowDown, times: 2);
      final cast = titleY('cast-title');
      await _key(tester, LogicalKeyboardKey.arrowDown);
      final related = titleY('related-title');
      expect(related, closeTo(675 * .44, 3), reason: 'the middle of the 675 dp page');
      expect(cast, lessThanOrEqualTo(675 * .44 + 15));
    });
  });
}
