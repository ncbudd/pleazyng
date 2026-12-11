import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/tv/debug/ng_legacy_detector.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_routes.dart';
import 'package:plezy/screens/sources/podcast_discover_screen.dart';
import 'package:plezy/screens/sources/podcasts_screen.dart';
import 'package:plezy/sources/source_controller.dart';
import 'package:plezy/sources/source_database.dart';
import 'package:plezy/sources/source_models.dart';
import 'package:provider/provider.dart';

import '../../sources/fixtures/memory_sources.dart';
import '../../test_helpers/theme.dart';
import '../kit/kit_board.dart' show loadNgFonts;

/// G3: the podcast pages as the NG sources page (hook sourcesPage), same filters and actions as his.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SourceDatabase db;
  late MemorySources sources;
  late Directory directory;

  setUpAll(loadNgFonts);
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ng-podcasts-');
    db = SourceDatabase(NativeDatabase.memory());
    sources = MemorySources(SourceRepository(db), directory);
    sources.sources = [
      FileSource(id: 'show', profileId: 'alice', kind: FileSourceKind.podcastRss, name: 'Example Show'),
    ];
    LocaleSettings.setLocaleSync(AppLocale.en);
    UiHooks.tvScreens = ngTvScreens;
  });
  tearDown(() async {
    UiHooks.tvScreens = null;
    sources.dispose();
    await db.close();
    await directory.delete(recursive: true);
  });

  Future<void> pump(WidgetTester tester, Widget screen) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1920, 1080);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ChangeNotifierProvider<SourceController>.value(
        value: sources,
        child: InputModeTracker(
          child: MaterialApp(
            theme: ThemeData(brightness: Brightness.dark, extensions: const [testMonoTokens]),
            home: screen,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
  }

  testWidgets('Podcasts: NG page with the episodes and shows kinds, show row and options', (tester) async {
    await pump(tester, const PodcastsScreen());
    expect(find.byType(NgSurface), findsOneWidget);
    expect(find.text(t.podcasts.title), findsWidgets);
    expect(find.text(t.podcasts.episodes), findsOneWidget);
    await tester.tap(find.text(t.podcasts.shows));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Example Show'), findsOneWidget);
    expect(find.text(t.podcasts.discover), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Podcast discover: NG page with both directories and the options panel', (tester) async {
    await pump(tester, const PodcastDiscoverScreen());
    expect(find.byType(NgSurface), findsOneWidget);
    expect(find.text('Apple Podcasts'), findsOneWidget);
    expect(find.text('Podcast Index'), findsOneWidget);
    await tester.tap(find.text('Podcast Index'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(t.podcasts.trending), findsOneWidget);
    expect(find.text(t.podcasts.indexHelp), findsOneWidget);
    await tester.tap(find.text(t.common.options));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(t.podcasts.indexSetup), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
