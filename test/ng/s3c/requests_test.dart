import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/navigation/main_screen_scope.dart';
import 'package:plezy/navigation/tv_screen_hooks.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_page.dart' show NgClock;
import 'package:plezy/ng/tv/requests/ng_requests.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import 's3c_board.dart';

/// The Requests tab and its dialog over Keith's RequestsScreen data (hb-04, dlg-12).

TvRequestsRequest _request({
  FocusNode? entry,
  List<String>? log,
  bool discover = false,
  bool loading = false,
  bool hasMore = true,
  List<TvRequestRow>? rows,
}) {
  final calls = log ?? <String>[];
  return TvRequestsRequest(
    title: t.seerr.requests,
    discover: discover,
    discoverLabel: t.discover.title,
    categories: const [
      ('movies', 'Movies'),
      ('shows', 'TV shows'),
      ('ebooks', 'E-books'),
      ('audiobooks', 'Audiobooks'),
    ],
    selectedCategory: 'movies',
    query: '',
    rows:
        rows ??
        const [
          TvRequestRow(id: 'movies:1', title: 'Project Hail Mary', status: 'Pending approval', is4k: true),
          TvRequestRow(id: 'movies:2', title: 'Alien: Earth', status: 'Processing', is4k: false),
          TvRequestRow(id: 'movies:3', title: 'Zootopia 2', status: 'Available', is4k: false),
          TvRequestRow(id: 'movies:4', title: 'Dune', status: 'Declined', is4k: true),
          TvRequestRow(id: 'movies:5', title: 'Shrinking', status: 'Requested', is4k: false),
        ],
    loading: loading,
    failed: false,
    hasMore: hasMore,
    revoked: false,
    entryFocus: entry ?? FocusNode(),
    onDiscover: (v) => calls.add('discover:$v'),
    onCategory: (id) => calls.add('category:$id'),
    onSearch: (q) => calls.add('search:$q'),
    onRefresh: () => calls.add('refresh'),
    onLoadMore: () => calls.add('more'),
    onOpen: (id) => calls.add('open:$id'),
  );
}

Widget _page(TvRequestsRequest r) => MainScreenFocusScope(
  focusSidebar: () {},
  sideNavigationWidth: NgTokens.tv.railRestWidth,
  child: Padding(
    padding: EdgeInsets.only(left: NgTokens.tv.railRestWidth),
    child: NgRequestsPage(request: r, showClock: true),
  ),
);

void main() {
  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await loadNgFonts();
    NgClock.debugNow = () => DateTime(2026, 12, 10, 20, 55);
  });
  tearDownAll(() => NgClock.debugNow = null);

  testWidgets('title and count, his chips and one row per request; golden', (tester) async {
    final entry = FocusNode();
    addTearDown(entry.dispose);
    await pumpCanvas(
      tester,
      Material(
        color: NgTokens.tv.base,
        child: _page(_request(entry: entry)),
      ),
      canvas: tvCanvas,
      golden: true,
    );
    entry.requestFocus();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text(t.seerr.requests), findsOneWidget);
    expect(find.text(t.ng.s3c.requests.count(n: 5)), findsOneWidget);
    expect(find.text('Project Hail Mary · 4K'), findsOneWidget);
    expect(find.text('Pending approval'), findsOneWidget);
    expect(find.text(t.fileSources.loadMore), findsOneWidget);
    expect(entry.hasFocus, isTrue);
    await expectCanvas('s3c-requests-1200');
  });

  testWidgets('chips, rows and load more call his methods', (tester) async {
    final log = <String>[];
    await pumpCanvas(
      tester,
      Material(
        color: NgTokens.tv.base,
        child: _page(_request(log: log)),
      ),
      canvas: tvCanvas,
    );

    await tester.tap(find.byKey(const ValueKey('ng-requests-discover')));
    await tester.tap(find.byKey(const ValueKey('ng-requests-cat-shows')));
    await tester.tap(find.byKey(const ValueKey('ng-requests-refresh')));
    await tester.tap(find.byKey(const ValueKey('ng-request-movies:3')));
    await tester.tap(find.byKey(const ValueKey('ng-requests-more')));
    expect(log, ['discover:true', 'category:shows', 'refresh', 'open:movies:3', 'more']);
  });

  testWidgets('no rows reads as no results; the load more row hides while loading', (tester) async {
    await pumpCanvas(
      tester,
      Material(
        color: NgTokens.tv.base,
        child: _page(_request(rows: const [])),
      ),
      canvas: tvCanvas,
    );
    expect(find.text(t.messages.noResultsFound), findsOneWidget);

    await pumpCanvas(
      tester,
      Material(color: NgTokens.tv.base, child: _page(_request(loading: true))),
      canvas: tvCanvas,
    );
    expect(find.text(t.fileSources.loadMore), findsNothing);
  });

  testWidgets('the request dialog: status, overview, his buttons; Close has focus; golden', (tester) async {
    final log = <String>[];
    final detail = TvRequestDetailRequest(
      title: 'Project Hail Mary · 4K',
      status: 'Pending approval',
      overview: 'A lone astronaut wakes up on a spacecraft with no memory.',
      actions: [
        TvRequestAction(label: t.common.close, onPressed: () => log.add('close')),
        TvRequestAction(label: t.seerr.withdrawRequest, onPressed: () => log.add('withdraw')),
        TvRequestAction(label: t.seerr.request, primary: true, onPressed: null),
      ],
    );
    await pumpCanvas(
      tester,
      Material(
        color: NgTokens.tv.base,
        child: NgRequestDetail(request: detail),
      ),
      canvas: tvCanvas,
      golden: true,
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('Pending approval'), findsOneWidget);
    expect(find.textContaining('lone astronaut'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(log, ['close']);
    await expectCanvas('s3c-request-detail-1200');
  });
}
