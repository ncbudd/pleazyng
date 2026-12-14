import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/tv/settings/pages/ng_set_mpv.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_routes.dart';

import '../../test_helpers/theme.dart';
import '../kit/kit_board.dart' show loadNgFonts;
import 's3c_board.dart';

/// The mpv.conf editor (set-30): the preset, one checked row per line, Add a line.

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNgFonts);
  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.en);
    UiHooks.tvScreens = ngTvScreens;
  });
  tearDown(() => UiHooks.tvScreens = null);

  const start =
      'hwdec=auto-safe\nvo=gpu-next\ndeband=yes\n# scale=ewa_lanczossharp\naudio-channels=7.1,5.1,stereo\nsub-auto=fuzzy';

  late String text;
  late List<TvMpvPreset> presets;
  final log = <String>[];

  Widget page() => Theme(
    data: ThemeData(brightness: Brightness.dark, extensions: const [testMonoTokens]),
    child: ColoredBox(
      color: const Color(0xFF14110F),
      child: StatefulBuilder(
        builder: (context, setState) => NgSetMpv(
          config: TvMpvConfig(
            text: text,
            onChanged: (v) => setState(() => text = v),
            presets: presets,
            onSavePreset: () async {
              log.add('save');
              setState(() => presets = [...presets, TvMpvPreset(name: 'Mine', text: text)]);
            },
            onLoadPreset: (i) async {
              log.add('load $i');
              setState(() => text = presets[i].text);
            },
            onDeletePreset: (i) async {
              log.add('delete $i');
              setState(() => presets = [...presets]..removeAt(i));
            },
          ),
        ),
      ),
    ),
  );

  setUp(() {
    text = start;
    presets = [const TvMpvPreset(name: 'Balanced', text: start)];
    log.clear();
  });

  testWidgets('one row per line; a line starting with # is off; OK toggles it; golden', (tester) async {
    await pumpCanvas(tester, page(), canvas: tvCanvas, golden: true);
    expect(find.text('hwdec=auto-safe'), findsOneWidget);
    expect(find.text('# scale=ewa_lanczossharp'), findsOneWidget);
    expect(find.text('Balanced'), findsOneWidget, reason: 'the preset that matches the file');
    await expectCanvas('set-30-mpv-lines-1200');

    await tester.tap(find.text('deband=yes'));
    await tester.pump();
    expect(text.split('\n')[2], '# deband=yes');
    await tester.tap(find.text('# scale=ewa_lanczossharp'));
    await tester.pump();
    expect(text.split('\n')[3], 'scale=ewa_lanczossharp');
    expect(text.split('\n').length, 6, reason: 'no line is lost');
  });

  testWidgets('Right on a line: move down and delete; Add a line appends', (tester) async {
    await pumpCanvas(tester, page(), canvas: tvCanvas);
    await tester.longPress(find.text('hwdec=auto-safe'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.ng.s3c.mpv.moveDown));
    await tester.pumpAndSettle();
    expect(text.split('\n').take(2), ['vo=gpu-next', 'hwdec=auto-safe']);

    await tester.longPress(find.text('sub-auto=fuzzy'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.mpvConfig.removeLine));
    await tester.pumpAndSettle();
    expect(text.contains('sub-auto'), isFalse);

    // Edit opens the on-screen keyboard with the line in it; Save keeps it.
    await tester.longPress(find.text('deband=yes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.common.edit));
    await tester.pumpAndSettle();
    expect(find.text(t.ng.s3.kit.save), findsOneWidget);
    await tester.tap(find.text(t.ng.s3.kit.save));
    await tester.pumpAndSettle();
    expect(text.contains('deband=yes'), isTrue);

    // Add a line opens the same keyboard, empty.
    await tester.tap(find.text(t.mpvConfig.addLine));
    await tester.pumpAndSettle();
    expect(find.text(t.ng.s3.kit.save), findsOneWidget);
  });

  testWidgets('the preset row lists the saved presets: load, save the current file, delete asks first', (tester) async {
    await pumpCanvas(tester, page(), canvas: tvCanvas);
    await tester.tap(find.text(t.ng.s3c.mpv.preset));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.mpvConfig.saveAsPreset));
    await tester.pumpAndSettle();
    expect(log, ['save']);

    await tester.tap(find.text(t.ng.s3c.mpv.preset));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Mine'));
    await tester.pumpAndSettle();
    expect(log, ['save'], reason: 'asks first');
    expect(find.text(t.mpvConfig.confirmDeletePreset), findsOneWidget);
    await tester.tap(find.text(t.mpvConfig.deletePreset).last);
    await tester.pumpAndSettle();
    expect(log, ['save', 'delete 1']);

    await tester.tap(find.text(t.ng.s3c.mpv.preset));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Balanced').last);
    await tester.pumpAndSettle();
    expect(log.last, 'load 0');
  });
}
