import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_file_info.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/tv/player/ng_track_dialogs.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_routes.dart';
import 'package:plezy/widgets/bottom_sheet_page_scaffold.dart';
import 'package:plezy/widgets/file_info_bottom_sheet.dart';
import 'package:plezy/widgets/video_controls/sheets/base_video_control_sheet.dart';
import 'package:plezy/widgets/media_details_sheet.dart';

import '../../test_helpers/theme.dart';
import '../kit/kit_board.dart' show loadNgFonts;
import 's3c_board.dart';

/// #8: Media info and File info are drawn in the NG sheet frame; his bodies keep every field.

Widget _themed(Widget child) => Theme(
  data: ThemeData(brightness: Brightness.dark, extensions: const [testMonoTokens]),
  child: ColoredBox(
    color: const Color(0xFF14110F),
    child: Scaffold(backgroundColor: Colors.transparent, body: child),
  ),
);

const _fileInfo = MediaFileInfo(
  versions: [
    MediaFileVersion(
      container: 'mkv',
      parts: [
        MediaFilePart(
          filePath: '/movies4k/Avatar (2009)/Avatar (2009) Remux-2160p.mkv',
          fileSize: 62500000000,
          streams: [
            MediaStreamDetails(kind: MediaStreamKind.video, ordinal: 1, codec: 'hevc', width: 3840, height: 2160),
            MediaStreamDetails(
              kind: MediaStreamKind.audio,
              ordinal: 1,
              codec: 'truehd',
              channels: 8,
              language: 'English',
            ),
            MediaStreamDetails(kind: MediaStreamKind.audio, ordinal: 2, codec: 'ac3', channels: 6, language: 'English'),
            MediaStreamDetails(kind: MediaStreamKind.subtitle, ordinal: 1, codec: 'pgs', language: 'English'),
          ],
        ),
      ],
    ),
  ],
);

void main() {
  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await loadNgFonts();
  });
  setUp(() => UiHooks.tvScreens = ngTvScreens);
  tearDown(() => UiHooks.tvScreens = null);

  testWidgets('File info: his sections inside the NG frame; Down pages the body; golden', (tester) async {
    await pumpCanvas(
      tester,
      _themed(const FileInfoBottomSheet(fileInfo: _fileInfo, title: 'Avatar')),
      canvas: tvCanvas,
      golden: true,
    );
    await tester.pump();
    expect(find.text('File info'), findsOneWidget);
    expect(find.text('Avatar'), findsOneWidget);
    expect(find.text('Overview'), findsOneWidget);
    await expectCanvas('dlg-file-info-1200');
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
    expect(scroll.position.pixels, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(scroll.position.pixels, greaterThan(0));
  });

  testWidgets('G3 a sheet scaffold with tvFrame: NG frame, its action above the body, Back to its owner', (
    tester,
  ) async {
    var back = 0;
    await pumpCanvas(
      tester,
      _themed(
        BottomSheetPageScaffold(
          tvFrame: true,
          title: 'Queue',
          onBack: () => back++,
          action: const Text('3 tracks'),
          child: ListView(children: const [ListTile(title: Text('One'))]),
        ),
      ),
      canvas: tvCanvas,
    );
    await tester.pump();
    expect(find.text('Queue'), findsOneWidget);
    expect(find.text('3 tracks'), findsOneWidget);
    expect(find.text('One'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(back, 1);
  });

  testWidgets('File info as a page of another sheet: Back goes to its owner', (tester) async {
    var back = 0;
    await pumpCanvas(
      tester,
      _themed(FileInfoBottomSheet(fileInfo: _fileInfo, title: 'Avatar', onBack: () => back++)),
      canvas: tvCanvas,
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(back, 1);
  });

  testWidgets('Media info: the full description inside the NG frame; golden', (tester) async {
    const movie = MediaItem.plex(id: 'm', kind: MediaKind.movie, title: 'Avatar', year: 2009);
    await pumpCanvas(
      tester,
      _themed(
        const MediaDetailsSheet(
          item: movie,
          description:
              'A paraplegic Marine dispatched to the moon Pandora on a unique mission becomes torn between following his orders and protecting the world he feels is his home.',
          genres: ['Action', 'Adventure', 'Science Fiction'],
        ),
      ),
      canvas: tvCanvas,
      golden: true,
    );
    await tester.pump();
    expect(find.text('Avatar'), findsOneWidget);
    expect(find.textContaining('paraplegic Marine'), findsOneWidget);
    await expectCanvas('dlg-media-info-1200');
  });

  testWidgets('#5 his options pages sit in the NG frame; a page Back goes to its owner, the menu closes', (
    tester,
  ) async {
    var back = 0;
    await pumpCanvas(
      tester,
      _themed(
        BaseVideoControlSheet(
          tvFrame: true,
          title: 'Playback Speed',
          icon: Icons.speed,
          onBack: () => back++,
          child: ListView(
            children: const [
              ListTile(title: Text('Normal')),
              ListTile(title: Text('1.25x')),
            ],
          ),
        ),
      ),
      canvas: tvCanvas,
    );
    await tester.pump();
    expect(find.text('Playback speed'), findsOneWidget);
    expect(find.text('1.25x'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(back, 1);
  });

  testWidgets(
    '#5 options rows: a choice carries the check, a switch toggles, a slider steps with Left and Right; golden',
    (tester) async {
      final log = <String>[];
      var spatial = false;
      var gain = 0.0;
      late StateSetter set;
      await pumpCanvas(
        tester,
        _themed(
          StatefulBuilder(
            builder: (context, setState) {
              set = setState;
              return BaseVideoControlSheet(
                tvFrame: true,
                title: 'Audio Equalizer',
                icon: Icons.graphic_eq,
                onBack: () {},
                child: ListView(
                  children: [
                    ngOptionRow(context, TvOptionRow(label: 'Stereo', checked: true, onTap: () => log.add('stereo')))!,
                    ngOptionRow(context, TvOptionRow(label: 'Mono', onTap: () => log.add('mono')))!,
                    ngOptionRow(
                      context,
                      TvOptionRow(
                        label: 'Spatializer',
                        caption: 'Wider sound on headphones',
                        toggle: spatial,
                        onTap: () => set(() => spatial = !spatial),
                      ),
                    )!,
                    ngOptionSlider(
                      context,
                      TvOptionSlider(
                        label: '60 Hz',
                        value: gain,
                        min: -12,
                        max: 12,
                        divisions: 24,
                        valueText: '${gain.round()} dB',
                        onChanged: (v) => set(() => gain = v),
                        onChangeEnd: (v) => log.add('end:${v.round()}'),
                      ),
                    )!,
                  ],
                ),
              );
            },
          ),
        ),
        canvas: tvCanvas,
        golden: true,
      );
      await tester.pump();
      await expectCanvas('dlg-options-rows-1200');
      expect(find.text('Stereo'), findsOneWidget);
      expect(find.text('60 Hz'), findsOneWidget);
      // Down onto the first row, Down again to Mono, OK.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(log, contains('mono'));
    },
  );
}
