import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/navigation/main_screen_scope.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/tv/kit/ng_buttons.dart';
import 'package:plezy/ng/tv/library/ng_watchlist_page.dart';

import '../../test_helpers/theme.dart';
import '../harness/ng_tv_harness.dart' show pressKey;
import '../kit/kit_board.dart' show loadNgFonts;
import 's3c_board.dart';

/// The TV Watchlist page: the choices over a grid of posters, each poster one stop for the remote.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNgFonts);
  setUp(() => LocaleSettings.setLocaleSync(AppLocale.en));

  final log = <String>[];
  const titles = ['Deep water', 'Open skies', 'Cold front'];
  const controls = ['All lists', 'Movies'];
  late FocusNode entry;
  late ValueNotifier<TvWatchlist> page;

  TvWatchlistCard card(int i) => TvWatchlistCard(
    id: 'poster:$i',
    title: titles[i],
    caption: '2025',
    cover: const ColoredBox(color: Color(0xFF3B3F8F)),
    onTap: () => log.add('open $i'),
    menu: [TvSourcesMenuItem(label: 'Remove from watchlist', onTap: () => log.add('remove $i'))],
  );

  TvWatchlist data({
    List<int> cards = const [0, 1, 2],
    TvSourcesAction? emptyAction,
    String query = '',
    TvSourcesAction? refresh,
    List<TvSourcesAction> more = const [],
  }) => TvWatchlist(
    title: 'Watchlist',
    loading: false,
    focusNode: entry,
    controls: [
      for (final (i, label) in controls.indexed)
        TvWatchlistControl(
          label: label,
          glyph: i == 0 ? 'list' : 'filter',
          selected: i == 1,
          onTap: () => log.add(label),
        ),
    ],
    query: query,
    searchLabel: 'Search',
    onSearch: (_) {},
    cards: [for (final i in cards) card(i)],
    emptyText: cards.isEmpty ? 'Nothing saved' : null,
    emptyAction: emptyAction,
    refresh: refresh,
    more: more,
  );

  final clear = TvSourcesAction(label: 'Clear filters', glyph: 'x', onTap: () => log.add('clear'));
  final emptyPill = find.byKey(const ValueKey('watchlist-empty-action'));
  final firstControl = find.byKey(const ValueKey('watchlist-control-0'));

  setUp(() {
    log.clear();
    entry = FocusNode();
    addTearDown(entry.dispose);
    page = ValueNotifier(data());
    addTearDown(page.dispose);
  });

  Widget host() => Theme(
    data: ThemeData(brightness: Brightness.dark, extensions: const [testMonoTokens]),
    child: Material(
      type: MaterialType.transparency,
      child: ValueListenableBuilder(
        valueListenable: page,
        builder: (context, value, _) => ngWatchlistPage(context, value)!,
      ),
    ),
  );

  String? focused() {
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null) return null;
    final texts = find.descendant(of: find.byWidget(context.widget), matching: find.byType(Text)).evaluate();
    return texts.map((e) => (e.widget as Text).data).firstWhere((s) => (s?.length ?? 0) > 1, orElse: () => null);
  }

  Future<void> openWatchlist(WidgetTester tester) async {
    await pumpCanvas(
      tester,
      MainScreenFocusScope(focusSidebar: () => log.add('sidebar'), sideNavigationWidth: 0, child: host()),
      canvas: tvCanvas,
    );
    await tester.pumpAndSettle();
    page.value.focusNode.requestFocus();
    await tester.pumpAndSettle();
  }

  testWidgets('requesting page focus lands on the first poster', (tester) async {
    await openWatchlist(tester);
    expect(focused(), titles[0]);
  });

  testWidgets('an empty watchlist focuses its action and Select runs it', (tester) async {
    page.value = data(cards: [], emptyAction: clear);
    await openWatchlist(tester);
    expect(tester.widget<NgPill>(emptyPill).focusNode?.hasPrimaryFocus, isTrue);
    await pressKey(tester, LogicalKeyboardKey.select);
    expect(log, ['clear']);
  });

  testWidgets('an empty watchlist without an action focuses the first control', (tester) async {
    page.value = data(cards: []);
    await openWatchlist(tester);
    expect(tester.widget<NgPill>(firstControl).focusNode?.hasPrimaryFocus, isTrue);
  });

  testWidgets('one Right moves to the second poster and Select opens only that title', (tester) async {
    await openWatchlist(tester);
    expect(focused(), titles[0]);
    await pressKey(tester, LogicalKeyboardKey.arrowRight);
    expect(focused(), titles[1]);
    await pressKey(tester, LogicalKeyboardKey.select);
    expect(log, ['open 1']);
  });

  testWidgets('Up reaches the controls and Down returns to the posters', (tester) async {
    await openWatchlist(tester);
    await pressKey(tester, LogicalKeyboardKey.arrowUp);
    expect(focused(), isIn(controls));
    await pressKey(tester, LogicalKeyboardKey.arrowDown);
    expect(focused(), isIn(titles));
  });

  testWidgets('Right stops at the last poster and Left from the first opens the sidebar', (tester) async {
    await openWatchlist(tester);
    await pressKey(tester, LogicalKeyboardKey.arrowRight);
    await pressKey(tester, LogicalKeyboardKey.arrowRight);
    expect(focused(), titles[2]);
    await pressKey(tester, LogicalKeyboardKey.arrowRight);
    expect(focused(), titles[2]);
    await pressKey(tester, LogicalKeyboardKey.arrowLeft);
    await pressKey(tester, LogicalKeyboardKey.arrowLeft);
    expect(focused(), titles[0]);
    expect(log, isEmpty);
    await pressKey(tester, LogicalKeyboardKey.arrowLeft);
    expect(log, ['sidebar']);
  });

  for (final hold in [true, false]) {
    final gesture = hold ? 'holding Select' : 'pressing Menu';
    testWidgets('$gesture opens the poster menu and Select runs the item', (tester) async {
      await openWatchlist(tester);
      await pressKey(tester, LogicalKeyboardKey.arrowRight);
      if (hold) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
        await tester.pump(const Duration(milliseconds: 600));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
        await tester.pumpAndSettle();
      } else {
        await pressKey(tester, LogicalKeyboardKey.contextMenu);
      }
      expect(find.text('Remove from watchlist'), findsOneWidget);
      expect(log, isEmpty);
      await pressKey(tester, LogicalKeyboardKey.select);
      expect(log, ['remove 1']);
    });
  }

  testWidgets('removing posters moves focus to the replacement and then the empty action', (tester) async {
    await openWatchlist(tester);
    await pressKey(tester, LogicalKeyboardKey.arrowRight);
    expect(focused(), titles[1]);

    page.value = data(cards: [0, 2]);
    await tester.pumpAndSettle();
    expect(focused(), titles[2]);
    page.value = data(cards: [2]);
    await tester.pumpAndSettle();
    expect(focused(), titles[2]);
    page.value = data(cards: [], emptyAction: clear);
    await tester.pumpAndSettle();
    expect(tester.widget<NgPill>(emptyPill).focusNode?.hasPrimaryFocus, isTrue);
  });

  testWidgets('coming back to the page returns to where the remote left it', (tester) async {
    final elsewhere = FocusNode(debugLabel: 'elsewhere');
    addTearDown(elsewhere.dispose);
    await pumpCanvas(
      tester,
      Column(
        children: [
          Focus(focusNode: elsewhere, child: const SizedBox(height: 1)),
          Expanded(child: host()),
        ],
      ),
      canvas: tvCanvas,
    );
    page.value.focusNode.requestFocus();
    await tester.pumpAndSettle();
    await pressKey(tester, LogicalKeyboardKey.arrowRight);
    expect(focused(), titles[1]);
    elsewhere.requestFocus();
    await tester.pumpAndSettle();
    page.value.focusNode.requestFocus();
    await tester.pumpAndSettle();
    expect(focused(), titles[1]);

    await pressKey(tester, LogicalKeyboardKey.arrowUp);
    final control = focused();
    expect(control, isIn([...controls, 'Search']));
    elsewhere.requestFocus();
    await tester.pumpAndSettle();
    page.value.focusNode.requestFocus();
    await tester.pumpAndSettle();
    expect(focused(), control);
  });

  testWidgets('controls show their labels and selection, the quoted query and optional refresh', (tester) async {
    await openWatchlist(tester);
    final refresh = find.byKey(const ValueKey('watchlist-refresh'));
    for (final (i, label) in controls.indexed) {
      final pill = find.byKey(ValueKey('watchlist-control-$i'));
      expect(find.descendant(of: pill, matching: find.text(label)), findsOneWidget);
      expect(tester.widget<NgPill>(pill).chosen, i == 1);
    }
    expect(find.widgetWithText(NgPill, 'Search'), findsOneWidget);
    expect(refresh, findsNothing);

    page.value = data(
      query: 'water',
      refresh: TvSourcesAction(label: 'Refresh', glyph: 'refresh', onTap: () => log.add('refresh')),
    );
    await tester.pumpAndSettle();
    final search = find.byKey(const ValueKey('watchlist-search'));
    expect(find.descendant(of: search, matching: find.text('“water”')), findsOneWidget);
    expect(tester.widget<NgPill>(refresh).label, 'Refresh');
  });

  testWidgets('more actions appear below the posters and only the enabled pill fires', (tester) async {
    page.value = data(
      more: [
        TvSourcesAction(label: 'Load more', glyph: 'plus', onTap: () => log.add('more')),
        TvSourcesAction(label: 'Retry', glyph: 'refresh', enabled: false, onTap: () => log.add('retry')),
      ],
    );
    await openWatchlist(tester);
    final bottom = tester.getBottomLeft(find.byKey(const ValueKey('poster:0'))).dy;
    for (final label in ['Load more', 'Retry']) {
      final pill = find.widgetWithText(NgPill, label);
      expect(tester.getTopLeft(pill).dy, greaterThan(bottom));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    expect(log, ['more']);
  });
}
