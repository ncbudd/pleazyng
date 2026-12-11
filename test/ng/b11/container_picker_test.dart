
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/navigation/tv_screen_hooks.dart';
import 'package:plezy/ng/tv/detail/ng_container_picker.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import '../s3c/s3c_board.dart';

/// Add to playlist / collection as an NG choice panel over his loaders (dlg-03 picker sheet).

late BuildContext _ctx;

TvContainerPickerRequest _request({
  required Future<TvContainerPage> Function(int, int) load,
  bool collection = false,
}) => TvContainerPickerRequest(
  title: collection ? 'Select collection' : 'Select playlist',
  searchHint: 'Search',
  emptyMessage: 'No playlists yet',
  collection: collection,
  loadPage: load,
);

Future<Future<String?>> _open(WidgetTester tester, TvContainerPickerRequest request, {bool golden = false}) async {
  await pumpCanvas(
    tester,
    Scaffold(
      backgroundColor: NgTokens.tv.base,
      body: Builder(
        builder: (context) {
          _ctx = context;
          return const SizedBox.expand();
        },
      ),
    ),
    canvas: tvCanvas,
    golden: golden,
  );
  final result = ngContainerPicker(_ctx, request);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  return result;
}

void main() {
  setUpAll(() async {
    await loadNgFonts();
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  testWidgets('New... first, the loaded playlists with counts, a smart playlist cannot be chosen; golden', (
    tester,
  ) async {
    final result = await _open(
      tester,
      _request(
        load: (start, size) async => const TvContainerPage(
          entries: [
            TvContainerEntry(id: 'p1', title: 'Weekend movies', itemCount: 12),
            TvContainerEntry(id: 'p2', title: 'Kids', itemCount: 3),
            TvContainerEntry(id: 'p3', title: 'Recently added', itemCount: 40, smart: true, enabled: false),
          ],
          totalCount: 3,
        ),
      ),
      golden: true,
    );
    expect(find.text('Select playlist'), findsOneWidget);
    expect(find.text(t.common.createNew), findsOneWidget);
    expect(find.text('Weekend movies'), findsOneWidget);
    expect(find.text('12 items'), findsOneWidget);
    await expectCanvas('dlg-03-container-picker-1200');
    await tester.tap(find.text('Recently added'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Weekend movies'), findsOneWidget);
    await tester.tap(find.text('Kids'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(await result, 'p2');
  });

  testWidgets('New... answers the create sentinel; pages load until the server count is reached', (tester) async {
    final starts = <int>[];
    final result = await _open(
      tester,
      _request(
        collection: true,
        load: (start, size) async {
          starts.add(start);
          return TvContainerPage(
            entries: [
              for (var i = 0; i < (start == 0 ? 100 : 20); i++)
                TvContainerEntry(id: 'c$start-$i', title: 'Set $start-$i'),
            ],
            totalCount: 120,
          );
        },
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(starts, [0, 100]);
    await tester.tap(find.text(t.common.createNew));
    await tester.pump(const Duration(milliseconds: 400));
    expect(await result, kCreateNewContainer);
  });

  testWidgets('a failed load offers Retry', (tester) async {
    var calls = 0;
    await _open(
      tester,
      _request(
        load: (start, size) async {
          calls++;
          if (calls == 1) throw StateError('offline');
          return const TvContainerPage(
            entries: [TvContainerEntry(id: 'p1', title: 'Back again')],
            totalCount: 1,
          );
        },
      ),
    );
    expect(find.text(t.common.retry), findsOneWidget);
    await tester.tap(find.text(t.common.retry));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Back again'), findsOneWidget);
  });
}
