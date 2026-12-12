import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_version.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_routes.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';

void main() {
  setUp(resetSharedPreferencesForTest);

  testWidgets('a Keep watching card with two copies plays by the rule instead of asking: progress first, else best', (
    tester,
  ) async {
    BuildContext? ctx;
    await tester.pumpWidget(
      Builder(
        builder: (c) {
          ctx = c;
          return const SizedBox();
        },
      ),
    );
    MediaItem copy(String id, int height, {int? offset, int? viewed}) => testMediaItem(
      id: id,
      kind: MediaKind.movie,
      title: 'Wildwood',
      serverId: 's1',
      libraryId: id,
      libraryTitle: height > 1080 ? 'Movies 4K' : 'Movies',
      durationMs: 7200000,
      viewOffsetMs: offset,
      lastViewedAt: viewed,
      mediaVersions: [MediaVersion(id: 'v$id', width: height * 16 ~/ 9, height: height)],
    );
    final hd = copy('hd', 1080);
    final uhd = copy('uhd', 2160);
    expect((await ngPickContinueCopy(ctx!, [hd, uhd]))?.id, 'uhd', reason: 'nothing in progress: the best copy');
    final started = copy('hd', 1080, offset: 600000, viewed: 100);
    expect((await ngPickContinueCopy(ctx!, [started, uhd]))?.id, 'hd', reason: 'the copy in progress resumes');
  });
}
