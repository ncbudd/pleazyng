import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/tv/detail/ng_more_panel.dart';
import 'package:plezy/widgets/media_context_menu.dart';

import '../../test_helpers/media_items.dart';
import '../kit/kit_board.dart' show loadNgFonts;
import '../s3c/s3c_board.dart';

late BuildContext _ctx;

Widget _page() => Scaffold(
  body: Builder(
    builder: (context) {
      _ctx = context;
      return const SizedBox.expand();
    },
  ),
);

const _choices = [
  MediaMenuChoice(value: 'play_from_beginning', label: 'Play from the beginning'),
  MediaMenuChoice(value: 'watch', label: 'Mark as watched'),
  MediaMenuChoice(value: 'details', label: 'View details'),
];

Future<void> _open(WidgetTester tester, MediaItem item) async {
  await pumpCanvas(tester, _page(), canvas: tvCanvas);
  unawaited(ngItemMenuPresenter(item)(_ctx, item.displayTitle, _choices));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  setUpAll(() async {
    await loadNgFonts();
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  testWidgets('a partly watched item: Resume comes first in the menu and holds focus, before Play from the start', (
    tester,
  ) async {
    final item = testMediaItem(
      id: 'm1',
      kind: MediaKind.movie,
      title: 'Film',
      durationMs: 7200000,
      viewOffsetMs: 1800000,
    );
    expect(item.hasActiveProgress, isTrue);
    await _open(tester, item);
    final resume = tester.getRect(find.byKey(const ValueKey('ng-more-$ngResumeValue')));
    final fromStart = tester.getRect(find.byKey(const ValueKey('ng-more-play_from_beginning')));
    expect(find.text('Resume'), findsOneWidget);
    expect(resume.top, lessThan(fromStart.top));
    var inResume = false;
    FocusManager.instance.primaryFocus?.context?.visitAncestorElements((e) {
      if (e.widget.key == const ValueKey('ng-more-$ngResumeValue')) inResume = true;
      return !inResume;
    });
    expect(inResume, isTrue, reason: 'focus starts on Resume');
  });

  testWidgets('an item that was not started has no Resume entry', (tester) async {
    final item = testMediaItem(id: 'm2', kind: MediaKind.movie, title: 'Film', durationMs: 7200000);
    await _open(tester, item);
    expect(find.text('Resume'), findsNothing);
    expect(find.byKey(const ValueKey('ng-more-play_from_beginning')), findsOneWidget);
  });
}
