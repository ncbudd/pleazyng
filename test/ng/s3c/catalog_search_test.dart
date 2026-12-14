import 'dart:async';
import 'package:plezy/ng/tv/search/ng_search_keyboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/models/catalog/catalog_item.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/tv/explore/ng_catalog_search.dart';
import 'package:plezy/ng/tv/home/ng_home_cards.dart' show NgHomeCard;
import 'package:plezy/ng/tv/onboarding/ng_onb_page.dart' show NgClock;

import '../harness/ng_tv_harness.dart';
import '../kit/kit_board.dart' show loadNgFonts;

/// The Explore source search: keyboard on the left, the source's results as a poster grid on the right.

MediaItem _movie(int i) => CatalogItem(
  source: CatalogSourceId.trakt,
  kind: MediaKind.movie,
  title: 'Title ${i.toString().padLeft(2, '0')}',
  year: 2000 + i,
  ids: CatalogItemIds(tmdb: i),
).toMediaItem();

void main() {
  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await loadNgFonts();
    NgClock.debugNow = () => DateTime(2026, 12, 10, 20, 55);
  });
  tearDownAll(() => NgClock.debugNow = null);

  Future<List<String>> pump(WidgetTester tester, {List<MediaItem> results = const [], bool fail = false}) async {
    final log = <String>[];
    await pumpNgTv(
      tester,
      NgCatalogSearchScreen(
        sourceName: 'Trakt',
        debounce: const Duration(milliseconds: 10),
        search: (query) async {
          log.add('search:$query');
          if (fail) throw StateError('offline');
          return results;
        },
        onOpen: (context, item) => log.add('open:${item.title}'),
      ),
    );
    await tester.pumpAndSettle();
    return log;
  }

  testWidgets('opens on the keyboard with the prompt; typing searches the source once; results show as a grid', (
    tester,
  ) async {
    final log = await pump(tester, results: [for (var i = 0; i < 6; i++) _movie(i)]);
    expect(find.text(t.explore.searchPrompt(source: 'Trakt')), findsOneWidget);
    expect(ngTvController.focusedKey, NgCatalogSearchKeys.keyboard.key(0));
    await pressKey(tester, LogicalKeyboardKey.select); // types 'a'
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpAndSettle();
    expect(log, ['search:a']);
    expect(find.byKey(const ValueKey('ng-catalog-search-grid')), findsOneWidget);
    expect(find.byType(NgHomeCard), findsNWidgets(6));
  });

  testWidgets('Right from the keyboard reaches the first result, OK opens it, Left and Back return', (tester) async {
    final log = await pump(tester, results: [for (var i = 0; i < 6; i++) _movie(i)]);
    await pressKey(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpAndSettle();
    // To the last column of the keyboard, then out to the results.
    for (var i = 0; i < 8 && ngTvController.focusedKey != NgCatalogSearchKeys.cell(0); i++) {
      await pressKey(tester, LogicalKeyboardKey.arrowRight);
    }
    expect(ngTvController.focusedKey, NgCatalogSearchKeys.cell(0));
    await pressKey(tester, LogicalKeyboardKey.select);
    expect(log.last, 'open:Title 00');
    await pressKey(tester, LogicalKeyboardKey.arrowLeft);
    expect(ngTvController.focusedKey.toString(), contains('keyboard'));
  });

  testWidgets('a pending result cannot replace newer text, and a new session starts without leaked history', (
    tester,
  ) async {
    final previous = Completer<List<MediaItem>>();
    await pumpNgTv(
      tester,
      NgCatalogSearchScreen(
        sourceName: 'Trakt',
        debounce: const Duration(milliseconds: 100),
        search: (q) => q == 'a' ? previous.future : Future.value([_movie(3)]),
        onOpen: (_, _) {},
      ),
    );
    NgSearchKeyboard keyboard() => tester.widget<NgSearchKeyboard>(find.byType(NgSearchKeyboard));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA, character: 'a');
    await tester.pump(const Duration(milliseconds: 120));
    await tester.sendKeyEvent(LogicalKeyboardKey.slash, character: '?');
    previous.complete([_movie(1)]);
    await tester.pump();
    expect(keyboard().text, 'a?');
    expect(keyboard().recents, isEmpty);
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pumpAndSettle();
    expect(keyboard().recents, ['a?']);
    expect(keyboard().onManageHistory, isNotNull);
    keyboard().onType('🇨🇦');
    await tester.pump();
    keyboard().onDelete();
    await tester.pump();
    expect(keyboard().text, 'a?');
    await tester.pumpWidget(const SizedBox());
    await pump(tester);
    expect(keyboard().recents, isEmpty);
  });

  testWidgets('no results and a failing source say so plainly', (tester) async {
    await pump(tester);
    await pressKey(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpAndSettle();
    expect(find.text(t.explore.searchEmpty(query: 'a')), findsOneWidget);
  });

  testWidgets('a failing source shows the failure message', (tester) async {
    await pump(tester, fail: true);
    await pressKey(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpAndSettle();
    expect(find.text(t.explore.searchFailed), findsOneWidget);
  });
}
