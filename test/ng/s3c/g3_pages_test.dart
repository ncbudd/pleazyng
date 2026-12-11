import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/tv/debug/ng_legacy_detector.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_routes.dart';
import 'package:plezy/screens/sources/comic_reading_lists_screen.dart';
import 'package:plezy/screens/sources/source_notes_screen.dart';
import 'package:plezy/screens/sources/source_widgets.dart';
import 'package:plezy/sources/comic_reading_list.dart';
import 'package:plezy/sources/source_controller.dart';
import 'package:plezy/sources/source_database.dart';
import 'package:plezy/sources/source_models.dart';
import 'package:plezy/utils/dialogs.dart';
import 'package:provider/provider.dart';

import '../../sources/fixtures/memory_sources.dart';
import '../../test_helpers/theme.dart';
import '../kit/kit_board.dart' show loadNgFonts;

/// G3: source and reader pages on the NG sources page (comic lists, notes), the inline error line, the choice helper.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNgFonts);
  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.en);
    UiHooks.tvScreens = ngTvScreens;
  });
  tearDown(() => UiHooks.tvScreens = null);

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pump(const Duration(milliseconds: 500));
  }

  Widget host(SourceController sources, Widget home) => ChangeNotifierProvider<SourceController>.value(
    value: sources,
    child: MaterialApp(
      theme: ThemeData(brightness: Brightness.dark, extensions: const [testMonoTokens]),
      home: home,
    ),
  );

  testWidgets('comic reading lists: list, issues, picker as the NG page and an override sticks', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1920, 1080);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = SourceDatabase(NativeDatabase.memory()), repo = SourceRepository(db);
    final sources = MemorySources(repo, Directory.systemTemp);
    addTearDown(db.close);
    addTearDown(sources.dispose);
    final list = ComicReadingList('Night run', [const ComicIssue('Orbit', '1')]);
    const key = 'importedComicReadingLists.v1';
    const file = PublicationFile(id: 'f', name: 'Orbit #1.cbz', mimeType: 'application/vnd.comicbook+zip');
    final entries = [
      for (final name in ['local', 'komga'])
        SourceEntry(
          sourceId: name,
          id: '1',
          title: 'Orbit from $name',
          kind: SourceItemKind.comic,
          files: const [file],
        ),
    ];
    await tester.runAsync(() async {
      await repo.cacheEntries('alice', entries);
      await repo.savePreference('alice', key, {'one': list.toJson()});
    });
    await tester.pumpWidget(host(sources, const ComicReadingListsScreen()));
    await settle(tester);
    expect(find.byType(NgSurface), findsOneWidget);
    await tester.tap(find.text('Night run'));
    await settle(tester);
    await settle(tester);
    expect(find.text('Orbit #1'), findsOneWidget);
    await tester.tap(find.text('Orbit #1'));
    await settle(tester);
    await settle(tester);
    expect(find.text('Orbit from komga'), findsOneWidget);
    await tester.tap(find.text('Orbit from komga'));
    await settle(tester);
    final state = await tester.runAsync(() => repo.preference('alice', key));
    expect(state!['one']['overrides']['0'], entries.last.key);
    expect(tester.takeException(), isNull);
  });

  testWidgets('notes: NG rows with the note text', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1920, 1080);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = SourceDatabase(NativeDatabase.memory()), repo = SourceRepository(db);
    final sources = MemorySources(repo, Directory.systemTemp);
    addTearDown(db.close);
    addTearDown(sources.dispose);
    const entry = SourceEntry(sourceId: 'local', id: 'b', title: 'A book', kind: SourceItemKind.ebook);
    await tester.runAsync(
      () => repo.saveAnnotation(
        'alice',
        BookAnnotation(
          id: 'n1',
          entryKey: entry.key,
          edition: 'e',
          mode: PublicationMode.reading,
          note: 'Remember this',
          updatedAt: 1,
        ),
      ),
    );
    await tester.pumpWidget(host(sources, const SourceNotesScreen(entry: entry)));
    await settle(tester);
    expect(find.byType(NgSurface), findsOneWidget);
    expect(find.text('Remember this'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('error line: NG alert line with the hook, his red text without', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.dark, extensions: const [testMonoTokens]),
        home: const Scaffold(body: SourceErrorMessage(message: 'Could not reach the server')),
      ),
    );
    expect(find.text('Could not reach the server'), findsOneWidget);
    expect(find.byType(Row), findsWidgets);
    UiHooks.tvScreens = null;
    await tester.pumpWidget(
      MaterialApp(
        home: const Scaffold(body: SourceErrorMessage(message: 'Could not reach the server')),
      ),
    );
    expect(find.byType(Row), findsNothing);
  });

  testWidgets('askTvChoice: null without the hook, the picked index with it', (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.dark, extensions: const [testMonoTokens]),
        home: Builder(
          builder: (c) {
            ctx = c;
            return const SizedBox.expand();
          },
        ),
      ),
    );
    UiHooks.tvScreens = null;
    expect(askTvChoice(ctx, title: 'Pick', labels: const ['a', 'b']), isNull);
    UiHooks.tvScreens = ngTvScreens;
    final answer = askTvChoice(ctx, title: 'Pick', labels: const ['Alpha', 'Beta'])!;
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Beta'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(await answer, 1);
  });
}
