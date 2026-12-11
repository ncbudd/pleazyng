import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/tv/music/ng_music_panels.dart';
import 'package:plezy/services/music/music_playback_service.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import '../s3c/s3c_board.dart';
import '../../test_helpers/media_items.dart';

class _Queue extends ChangeNotifier implements MusicPlaybackService {
  _Queue(this.queue);
  @override
  List<MediaItem> queue;
  @override
  int currentIndex = 1;
  @override
  bool shuffled = false;
  @override
  MusicRepeatMode repeatMode = MusicRepeatMode.off;
  @override
  int get queueSessionRevision => 1;
  int? jumped;
  int? removed;
  @override
  Future<void> jumpTo(int index) async => jumped = index;
  @override
  void removeAt(int index) {
    removed = index;
    queue = [...queue]..removeAt(index);
    notifyListeners();
  }

  @override
  void toggleShuffle() {
    shuffled = !shuffled;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(() async {
    await loadNgFonts();
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  testWidgets('the queue panel lists the tracks, jumps on OK and follows his shuffle state', (tester) async {
    final service = _Queue([
      for (var i = 0; i < 3; i++) testMediaItem(id: 't$i', kind: MediaKind.track, title: 'Song $i'),
    ]);
    await pumpCanvas(tester, NgQueuePanel(service: service), canvas: tvCanvas);
    expect(find.text('Song 0'), findsOneWidget);
    expect(find.text('Song 2'), findsOneWidget);
    await tester.tap(find.text('Song 2'));
    await tester.pumpAndSettle();
    expect(service.jumped, 2);
    await tester.tap(find.text(t.common.shuffle));
    await tester.pumpAndSettle();
    expect(service.shuffled, isTrue);
  });

  testWidgets('the signal path panel shows each fact', (tester) async {
    await pumpCanvas(
      tester,
      const NgSignalPathPanel(title: 'Signal path', rows: [('Codec', 'FLAC'), ('Channels', '2')]),
      canvas: tvCanvas,
    );
    expect(find.text('Signal path'), findsOneWidget);
    expect(find.text('FLAC'), findsOneWidget);
  });
}
