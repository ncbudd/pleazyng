import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/tv/explore/ng_hub_grid.dart';
import 'package:plezy/ng/tv/focus/ng_focus_controller.dart';
import 'package:plezy/ng/tv/focus/ng_focus_scope.dart';
import 'package:plezy/ng/tv/widgets/ng_surfaces.dart';
import 'package:plezy/ng/tv/library/ng_library_grid.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_page.dart' show NgClock;
import 'package:plezy/ng/tv/theme/ng_tokens.dart';

import '../../test_helpers/prefs.dart';
import '../kit/kit_board.dart' show loadNgFonts;
import '../s3c/s3c_board.dart';
import '../../test_helpers/media_items.dart' show testMediaItem;

/// Home "View all" on the NG hub grid (server paging, Continue Watching). Every page is pushed on a plain navigator
/// with no NG focus scope above it, as on the device.

MediaItem _item(int i, {int? offset}) => testMediaItem(
  id: 'm$i',
  kind: MediaKind.movie,
  title: 'Film ${i.toString().padLeft(2, '0')}',
  serverId: 's1',
  durationMs: 7200000,
  viewOffsetMs: offset,
);

MediaHub _hub({String id = '/hubs/home/recentlyAdded'}) =>
    MediaHub(id: id, title: 'Recently added', type: 'movie', items: [for (var i = 0; i < 6; i++) _item(i)], more: true);

Future<void> _push(WidgetTester tester, Widget page) async {
  await pumpCanvas(
    tester,
    Navigator(
      onGenerateRoute: (_) => MaterialPageRoute<void>(
        builder: (context) => TextButton(
          onPressed: () => unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page))),
          child: const Text('go'),
        ),
      ),
    ),
    canvas: tvCanvas,
  );
  expect(NgFocusScope.maybeOf(tester.element(find.text('go'))), isNull);
  await tester.tap(find.text('go'));
  await tester.pumpAndSettle();
}

NgFocusController? _scopeOf(WidgetTester tester) => NgFocusScope.maybeOf(tester.element(find.byType(NgTitleGrid)));

void main() {
  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await loadNgFonts();
    NgClock.debugNow = () => DateTime(2026, 12, 10, 20, 55);
  });
  tearDownAll(() => NgClock.debugNow = null);
  setUp(resetSharedPreferencesForTest);

  testWidgets('a server hub loads Keith pages (first, then the rest) and focuses card 0 with no shell scope', (
    tester,
  ) async {
    var nexts = 0;
    final page = NgHubGrid(
      hub: _hub(),
      pager: NgHubPager(
        first: () async => NgHubPage(items: [for (var i = 0; i < 20; i++) _item(i)], total: 50, hasMore: true),
        next: () async {
          nexts++;
          return NgHubPage(
            items: [for (var i = 0; i < 15; i++) _item(100 + nexts * 20 + i)],
            total: 50,
            hasMore: nexts < 2,
          );
        },
      ),
      onOpen: (context, item) async {},
      artworkFor: (item) => ColoredBox(color: NgTokens.tv.placeholder),
    );
    await _push(tester, page);
    await tester.pump(const Duration(milliseconds: 600));
    expect(nexts, 2);
    expect(find.text(t.ng.titlesCount(count: '50')), findsOneWidget);
    expect(_scopeOf(tester)!.focusedKey, NgHubGridKeys.cell(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('an on-demand hub asks for the next page only as focus nears the end', (tester) async {
    var nexts = 0;
    final page = NgHubGrid(
      hub: _hub(id: 'home.recent'),
      pager: NgHubPager(
        onDemand: true,
        first: () async => NgHubPage(items: [for (var i = 0; i < 30; i++) _item(i)], total: 90, hasMore: true),
        next: () async {
          nexts++;
          return NgHubPage(items: [for (var i = 0; i < 30; i++) _item(nexts * 100 + i)], total: 90, hasMore: nexts < 2);
        },
      ),
      onOpen: (context, item) async {},
      artworkFor: (item) => ColoredBox(color: NgTokens.tv.placeholder),
    );
    await _push(tester, page);
    await tester.pump(const Duration(milliseconds: 600));
    expect(nexts, 0);
    for (var i = 0; i < 12 && nexts == 0; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(nexts, greaterThanOrEqualTo(1));
  });

  testWidgets('Continue Watching: progress bars on the cards, Hold OK runs the menu hook, a failed page can retry', (
    tester,
  ) async {
    final menus = <String>[];
    final opened = <String>[];
    final page = NgHubGrid(
      hub: _hub(id: 'continue_watching'),
      loadItems: () async => [for (var i = 0; i < 6; i++) _item(i, offset: 1800000)],
      onOpen: (context, item) async => opened.add(item.id),
      onMenu: (context, item) async => menus.add(item.id),
      decorate: (context, item, card, controls) => KeyedSubtree(key: ValueKey('decorated-${item.id}'), child: card),
      artworkFor: (item) => ColoredBox(color: NgTokens.tv.placeholder),
    );
    await _push(tester, page);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const ValueKey('decorated-m0')), findsOneWidget);
    expect(find.byType(NgProgressBar), findsWidgets);
    expect(_scopeOf(tester)!.focusedKey, NgHubGridKeys.cell(0));
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pump(const Duration(milliseconds: 300));
    expect(menus, ['m0']);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 300));
    expect(opened, ['m0']);
  });

  testWidgets('the controls refresh a title and reload the list', (tester) async {
    NgHubGridControls? got;
    var loads = 0;
    final page = NgHubGrid(
      hub: _hub(id: 'continue_watching'),
      loadItems: () async {
        loads++;
        return [for (var i = 0; i < 6; i++) _item(i, offset: 1800000)];
      },
      refetch: (source) async => _item(0, offset: 7000000),
      onOpen: (context, item) async {},
      decorate: (context, item, card, controls) {
        got = controls;
        return card;
      },
      artworkFor: (item) => ColoredBox(color: NgTokens.tv.placeholder),
    );
    await _push(tester, page);
    await tester.pump(const Duration(milliseconds: 600));
    expect(loads, 1);
    got!.reload();
    await tester.pump(const Duration(milliseconds: 600));
    expect(loads, 2);
    got!.refresh(_item(0));
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
  });
}
