import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/focus/focusable_action_bar.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/widgets/title_copy_strip.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/core/detail/ng_episode_controller.dart';
import 'package:plezy/ng/tv/detail/ng_episode_page.dart';
import 'package:plezy/ng/tv/detail/ng_movie_page.dart';
import 'package:plezy/ng/tv/detail/ng_show_page.dart';

import '../../test_helpers/media_items.dart';
import 'detail_fixtures.dart';

import 'package:plezy/ng/tv/detail/ng_catalog_detail_page.dart';
import 'package:plezy/ng/tv/kit/ng_buttons.dart';
import 'package:plezy/ng/tv/kit/ng_foreign_focus.dart';

import '../../test_helpers/theme.dart';
import '../kit/kit_board.dart' show loadNgFonts;
import 's3c_board.dart';

class _Shows extends FakeDetailSource {
  _Shows(this.episodes);
  final Map<String, MediaItem> episodes;
  @override
  Future<MediaItem?> onDeck(MediaItem show) async => episodes[show.serverId];
}

/// The Explore / Search title page of something that is not (or not only) in the library: one row of the kit's
/// pills, the viewer's own copy first.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNgFonts);
  setUp(() => LocaleSettings.setLocaleSync(AppLocale.en));

  final log = <String>[];
  setUp(log.clear);

  TvCatalogDetailRequest request({List<TvCatalogCopy> copies = const []}) => TvCatalogDetailRequest(
    title: 'A Sample Film',
    metaLine: '2024 · 1h 52m',
    overview: 'Two people meet on a train.',
    actions: [
      TvCatalogAction(
        id: 'request',
        glyph: 'plus',
        label: 'Request',
        onPressed: () => log.add('request'),
        primary: true,
      ),
      TvCatalogAction(id: 'trailer', glyph: 'play', label: 'Trailer', onPressed: () => log.add('trailer')),
    ],
    libraryCopies: copies,
    onBack: () => log.add('back'),
  );

  Widget host(TvCatalogDetailRequest value) => Theme(
    data: ThemeData(brightness: Brightness.dark, extensions: const [testMonoTokens]),
    child: Material(
      type: MaterialType.transparency,
      child: Builder(builder: (context) => ngCatalogDetail(context, value)!),
    ),
  );

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  testWidgets('a title the viewer does not have: the catalog actions as kit pills, the first with focus', (
    tester,
  ) async {
    await pumpCanvas(tester, host(request()), canvas: tvCanvas);
    await tester.pumpAndSettle();
    expect(find.byType(NgPill), findsNWidgets(2));
    await press(tester, LogicalKeyboardKey.select);
    expect(log, ['request']);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.select);
    expect(log, ['request', 'trailer']);
  });

  testWidgets('the cast row is walked with the remote, and coming back up brings the title back', (tester) async {
    final below = FocusNode(debugLabel: 'below');
    addTearDown(below.dispose);
    final value = TvCatalogDetailRequest(
      title: 'A Sample Film',
      metaLine: '2024 · 1h 52m',
      overview: 'Two people meet on a train.',
      actions: [TvCatalogAction(id: 'request', glyph: 'plus', label: 'Request', onPressed: () {}, primary: true)],
      cast: [for (var i = 0; i < 4; i++) TvCatalogPerson(name: 'Person $i', role: 'Role $i')],
      providerSections: Column(
        children: [
          const SizedBox(height: 900),
          Focus(focusNode: below, child: const SizedBox(width: 200, height: 40)),
        ],
      ),
      onBack: () {},
    );
    await pumpCanvas(tester, host(value), canvas: tvCanvas);
    await tester.pumpAndSettle();
    bool on(String name) => Focus.of(tester.element(find.text(name))).hasPrimaryFocus;
    double offset() =>
        tester.widget<SingleChildScrollView>(find.byType(SingleChildScrollView).first).controller!.offset;

    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(on('Person 0'), isTrue);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(on('Person 1'), isTrue);

    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(below.hasPrimaryFocus, isTrue);
    expect(offset(), greaterThan(0));

    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(on('Person 0') || on('Person 1'), isTrue);
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(on('Request'), isTrue);
    expect(offset(), 0);
  });

  testWidgets('a shared control in the provider sections gets the TV focus ring while it holds the remote', (
    tester,
  ) async {
    var pressed = 0;
    final value = TvCatalogDetailRequest(
      title: 'A Sample Film',
      metaLine: '2024 · 1h 52m',
      actions: [TvCatalogAction(id: 'request', glyph: 'plus', label: 'Request', onPressed: () {}, primary: true)],
      providerSections: Align(
        alignment: Alignment.centerLeft,
        child: TextButton(onPressed: () => pressed++, child: const Text('Extras')),
      ),
      onBack: () {},
    );
    await pumpCanvas(tester, host(value), canvas: tvCanvas);
    await tester.pumpAndSettle();
    final ring = find.descendant(of: find.byType(NgForeignFocusRing), matching: find.byType(CustomPaint)).first;
    expect(tester.renderObject(ring), isNot(paints..rrect()));
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(Focus.of(tester.element(find.text('Extras'))).hasPrimaryFocus, isTrue);
    expect(tester.renderObject(ring), paints..rrect());
    await press(tester, LogicalKeyboardKey.select);
    expect(pressed, 1);
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(tester.renderObject(ring), isNot(paints..rrect()));
  });

  testWidgets('the TV focus ring follows a focused control while its provider shelf scrolls', (tester) async {
    final focus = FocusNode(debugLabel: 'scrolling provider action');
    final scroll = ScrollController();
    addTearDown(focus.dispose);
    addTearDown(scroll.dispose);
    final value = TvCatalogDetailRequest(
      title: 'A Sample Film',
      metaLine: '2024 · 1h 52m',
      actions: [TvCatalogAction(id: 'request', glyph: 'plus', label: 'Request', onPressed: () {}, primary: true)],
      providerSections: SizedBox(
        width: 300,
        height: 80,
        child: ListView(
          controller: scroll,
          scrollDirection: Axis.horizontal,
          children: [
            SizedBox(
              width: 120,
              child: TextButton(focusNode: focus, onPressed: () {}, child: const Text('Extras')),
            ),
            const SizedBox(width: 120),
            const SizedBox(width: 120),
          ],
        ),
      ),
      onBack: () {},
    );
    await pumpCanvas(tester, host(value), canvas: tvCanvas);
    await tester.pumpAndSettle();
    focus.requestFocus();
    await tester.pumpAndSettle();
    final ring = find.descendant(of: find.byType(NgForeignFocusRing), matching: find.byType(CustomPaint)).first;

    Future<List<int>> paintRing() async {
      final customPaint = tester.widget<CustomPaint>(ring);
      final size = tester.getSize(ring);
      final recorder = ui.PictureRecorder();
      customPaint.foregroundPainter!.paint(ui.Canvas(recorder), size);
      final picture = recorder.endRecording();
      try {
        return (await tester.runAsync(() async {
          final image = await picture.toImage(size.width.ceil(), size.height.ceil());
          try {
            final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
            return bytes!.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes).toList();
          } finally {
            image.dispose();
          }
        }))!;
      } finally {
        picture.dispose();
      }
    }

    final before = await paintRing();
    expect(before.any((byte) => byte != 0), isTrue);
    scroll.jumpTo(30);
    await tester.pump();
    await tester.pump();
    final after = await paintRing();
    expect(after, isNot(equals(before)));
  });

  testWidgets('a title already in a library leads with that copy, so OK opens the page that plays it', (tester) async {
    await pumpCanvas(
      tester,
      host(
        request(
          copies: [TvCatalogCopy(title: 'Tower', subtitle: 'Movies', onOpen: () => log.add('copy'))],
        ),
      ),
      canvas: tvCanvas,
    );
    await tester.pumpAndSettle();
    expect(find.text(t.ng.inLibrary(title: 'Tower')), findsOneWidget);
    expect(find.text('Movies'), findsOneWidget);
    expect(find.byType(NgPill), findsNWidgets(3));
    await press(tester, LogicalKeyboardKey.select);
    expect(log, ['copy']);
    // The catalog actions follow it in the same row.
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.select);
    expect(log, ['copy', 'request']);
  });

  testWidgets('several copies each get a pill that says which', (tester) async {
    await pumpCanvas(
      tester,
      host(
        request(
          copies: [
            TvCatalogCopy(title: 'Movies', subtitle: '4K', onOpen: () => log.add('a')),
            TvCatalogCopy(title: 'Kids', subtitle: '1080p', onOpen: () => log.add('b')),
          ],
        ),
      ),
      canvas: tvCanvas,
    );
    await tester.pumpAndSettle();
    expect(find.text(t.ng.inLibrary(title: 'Movies')), findsOneWidget);
    expect(find.text(t.ng.inLibrary(title: 'Kids')), findsOneWidget);
    expect(find.text('4K'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.select);
    expect(log, ['b']);
  });

  MediaItem copy(String server, int height, {MediaKind kind = MediaKind.movie, int number = 1}) => testMediaItem(
    id: '101',
    kind: kind,
    title: 'A Sample Film',
    serverId: server,
    serverName: 'Server $server',
    libraryTitle: kind == MediaKind.movie ? 'Movies' : 'TV',
    parentIndex: kind == MediaKind.episode ? 1 : null,
    index: kind == MediaKind.episode ? number : null,
    mediaVersions: kind == MediaKind.show
        ? null
        : [boardVersion(id: server, height: height, videoCodec: 'hevc', audioCodec: 'aac', channels: 2)],
  );

  testWidgets('narrow native copy row keeps the selected server and original version index after sorting', (
    tester,
  ) async {
    final first = copy('one', 1080);
    final second = copy(
      'two',
      720,
    ).copyWith(mediaVersions: [...copy('two', 720).mediaVersions!, ...copy('two', 2160).mediaVersions!]);
    final options = titleCopyChoices(first, [first, second, second, copy('not-movie', 0, kind: MediaKind.show)]);
    expect(options.map((o) => '${o.item.serverId}#${o.index}'), ['two#1', 'one#0', 'two#0']);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: TitleCopyStrip(
              choices: options,
              selectedKey: first.globalKey,
              onPlay: (item, index) => log.add('${item.serverId}#$index'),
              onShow: (_) => fail('Movies must play the selected version'),
              onExplore: () => log.add('explore'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('detail-copy-two:101#1')));
    final last = find.byKey(const ValueKey('detail-copy-two:101#0'));
    final bar = tester.state<FocusableActionBarState>(find.byType(FocusableActionBar));
    bar.requestFocusOnFirst();
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(bar.getFocusNode(2)?.hasFocus, isTrue);
    expect(tester.getCenter(last).dx, inInclusiveRange(0, 320));
    await press(tester, LogicalKeyboardKey.select);
    final provider = find.byKey(const ValueKey('detail-explore'));
    await tester.ensureVisible(provider);
    await tester.pumpAndSettle();
    await tester.tap(provider);
    expect(log, ['two#1', 'two#0', 'explore']);
  });

  testWidgets('native show choices open the other server instead of playing a series ID', (tester) async {
    final first = copy('a', 0, kind: MediaKind.show);
    final second = copy('b', 0, kind: MediaKind.show);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TitleCopyStrip(
            choices: titleCopyChoices(first, [second]),
            selectedKey: first.globalKey,
            onPlay: (_, _) => fail('A show is not a playable file'),
            onShow: (item) => log.add(item.globalKey),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('detail-copy-b:101#0')));
    expect(log, ['b:101']);
  });

  testWidgets('catalog movies use the movie page and retain an enriched second server with the same local ID', (
    tester,
  ) async {
    final hd = copy('one', 1080);
    final uhd = copy('two', 2160);
    final actions = FakeDetailActions();
    final source = FakeDetailSource();
    final copies = ValueNotifier([hd]);
    addTearDown(copies.dispose);
    await pumpCanvas(
      tester,
      ValueListenableBuilder<List<MediaItem>>(
        valueListenable: copies,
        builder: (context, list, _) => ngCatalogDetail(
          context,
          TvCatalogDetailRequest(
            title: hd.displayTitle,
            metaLine: '',
            matches: list,
            onExplore: () => log.add('explore'),
            onBack: () {},
          ),
          source: source,
          actions: actions,
        )!,
      ),
      canvas: tvCanvas,
    );
    await tester.pumpAndSettle();
    expect(find.byType(NgMoviePage), findsOneWidget);
    expect(find.byType(NgPlayTile), findsOneWidget);
    copies.value = [hd, uhd, hd, copy('wrong-kind', 1080, kind: MediaKind.show)];
    await tester.pumpAndSettle();
    final tiles = tester.widgetList<NgPlayTile>(find.byType(NgPlayTile)).toList();
    expect(tiles, hasLength(2));
    expect(tiles.first.title, contains('4K'));
    expect(tiles.first.subtitle, contains('Server two'));
    expect(tiles.last.subtitle, contains('Server one'));
    expect(find.text(t.ng.s3c.detail.compare), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ng-tile-two:101#0')));
    expect(actions.calls, contains('play two:101#0'));
    copies.value = [hd];
    await tester.pumpAndSettle();
    expect(find.byType(NgPlayTile), findsOneWidget);
    expect(find.text(t.ng.s3c.detail.compare), findsNothing);
    expect(find.byKey(const ValueKey('catalog-provider')), findsOneWidget);
  });

  testWidgets('a series offers the actual next episode on each matched server', (tester) async {
    final a = copy('a', 0, kind: MediaKind.show);
    final b = copy('b', 0, kind: MediaKind.show);
    final source = _Shows({
      'a': copy('a', 1080, kind: MediaKind.episode).copyWith(id: 'first'),
      'b': copy('b', 2160, kind: MediaKind.episode, number: 4).copyWith(id: 'fourth'),
    });
    final actions = FakeDetailActions();
    await pumpCanvas(
      tester,
      Builder(
        builder: (context) => ngCatalogDetail(
          context,
          TvCatalogDetailRequest(title: a.displayTitle, metaLine: '', matches: [a, b], onBack: () {}),
          source: source,
          actions: actions,
        )!,
      ),
      canvas: tvCanvas,
    );
    await tester.pumpAndSettle();
    expect(find.byType(NgShowPage), findsOneWidget);
    final tiles = tester.widgetList<NgPlayTile>(find.byType(NgPlayTile)).toList();
    expect(tiles, hasLength(2));
    expect(tiles.last.subtitle, contains('Server b'));
    expect(tiles.last.title, contains('E4'));
    await tester.tap(find.byKey(const ValueKey('ng-show-play-b:101')));
    expect(actions.calls, contains('episode fourth'));
    await tester.tap(find.byKey(const ValueKey('ng-show-copies')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ng-show-choice-b:101')));
    await tester.pumpAndSettle();
    expect(actions.calls, contains('open 101'));
  });

  testWidgets('episode copies remain reachable past the right edge and exclude different episodes', (tester) async {
    final episode = copy('0', 1080, kind: MediaKind.episode);
    final source = FakeDetailSource(
      copyList: [
        for (int i = 0; i < 9; i++) copy('$i', 1080, kind: MediaKind.episode),
        copy('wrong', 2160, kind: MediaKind.episode, number: 2),
      ],
    );
    final controller = NgEpisodeController(item: episode, source: source);
    addTearDown(controller.dispose);
    await controller.load();
    final actions = FakeDetailActions();
    await pumpCanvas(tester, NgEpisodePage(controller: controller, actions: actions));
    await tester.pumpAndSettle();
    expect(controller.options, hasLength(9));
    expect(find.byType(NgPlayTile), findsNWidgets(9));
    expect(find.text(t.ng.s3c.detail.compare), findsOneWidget);
    final last = find.byKey(const ValueKey('ng-tile-8:101#0'));
    await tester.ensureVisible(last);
    await tester.pumpAndSettle();
    await tester.tap(last);
    expect(actions.calls, contains('play 8:101#0'));
    final compare = find.text(t.ng.s3c.detail.compare);
    await tester.ensureVisible(compare);
    await tester.pumpAndSettle();
    await tester.tap(compare);
    await tester.pumpAndSettle();
    final other = find.byKey(const ValueKey('ng-compare-7:101#0'));
    await tester.ensureVisible(other);
    await tester.pumpAndSettle();
    expect(tester.getSize(other).width, greaterThan(140));
    await tester.tap(other);
    await tester.pumpAndSettle();
    expect(actions.calls, contains('play 7:101#0'));
  });
}
