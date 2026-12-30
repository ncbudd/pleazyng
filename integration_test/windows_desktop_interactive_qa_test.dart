import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:plezy/main.dart' as app;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final events = <Map<String, Object?>>[];
  var status = 'running';

  void saveEvidence() {
    final root = Platform.environment['PLEAZYNG_QA_EVIDENCE'];
    if (root == null || root.isEmpty) return;

    final directory = Directory(root)..createSync(recursive: true);
    final output = File('${directory.path}${Platform.pathSeparator}integration-events.json');
    final contents = const JsonEncoder.withIndent('  ').convert({
      'source': Platform.environment['GITHUB_SHA'],
      'architecture': Platform.environment['PLEAZYNG_ARCH'],
      'status': status,
      'events': events,
    });
    output.writeAsStringSync('$contents\n', flush: true);
  }

  void record(String action, String control) {
    events.add({'action': action, 'control': control});
    saveEvidence();
  }

  Future<void> waitForAny(WidgetTester tester, List<Finder> candidates, String description) async {
    final deadline = DateTime.now().add(const Duration(seconds: 90));
    while (DateTime.now().isBefore(deadline)) {
      if (candidates.any((candidate) => candidate.evaluate().isNotEmpty)) return;
      await tester.pump(const Duration(milliseconds: 250));
    }
    throw TestFailure('Pleazyng did not show $description');
  }

  Future<void> waitFor(WidgetTester tester, Finder finder, String description) async {
    await waitForAny(tester, [finder], description);
  }

  Future<void> tap(WidgetTester tester, Finder finder, String control) async {
    await waitFor(tester, finder, control);
    await tester.ensureVisible(finder.first);
    await tester.tap(finder.first);
    await tester.pump(const Duration(milliseconds: 500));
    record('tap', control);
  }

  testWidgets('runs first-use, local files, settings, theme and downloads flows', (tester) async {
    try {
      app.main();

      final importPrompt = find.text('Import an existing media library?');
      await waitForAny(tester, [
        importPrompt,
        find.text('Connect to Jellyfin'),
        find.text('Sign in with Plex'),
        find.text('Use files and books'),
      ], 'first-run or connection choices');
      if (importPrompt.evaluate().isNotEmpty) {
        await tap(tester, find.text('Start fresh'), 'Start fresh');
      }

      await tap(tester, find.text('Use files and books'), 'Use files and books');
      await waitFor(tester, find.textContaining('Add a source or import a book'), 'empty files and books library');
      record('assert-visible', 'Add a source or import a book');

      final addSource = find.text('Add source');
      if (addSource.evaluate().isNotEmpty) {
        await tap(tester, addSource, 'Add source');
        record('open-menu', 'Add source');
        await tester.pageBack();
        await tester.pump(const Duration(milliseconds: 500));
        record('dismiss', 'Add source menu');
      }

      final settings = find.text('Settings');
      if (settings.evaluate().isEmpty) {
        await tap(tester, find.text('More'), 'More');
        record('open-menu', 'More navigation');
        await waitFor(tester, settings, 'Settings in More navigation');
      }
      await tap(tester, settings, 'Settings');
      await waitFor(tester, find.text('Appearance'), 'Settings categories');
      record('assert-visible', 'Appearance');
      await tap(tester, find.text('Video Playback'), 'Video Playback');
      await waitFor(tester, find.text('Player'), 'Video Playback settings');
      record('assert-visible', 'Player');
      await tester.pageBack();
      await tester.pump(const Duration(milliseconds: 500));

      await tap(tester, find.text('Appearance'), 'Appearance');
      await tap(tester, find.text('Theme'), 'Theme');
      await tap(tester, find.text('Dark'), 'Dark');
      await tester.pageBack();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pageBack();
      await tester.pump(const Duration(milliseconds: 500));
      await waitFor(tester, find.text('Video Playback'), 'Settings categories after Appearance');
      await tester.pageBack();
      await tester.pump(const Duration(milliseconds: 500));
      await waitFor(tester, find.textContaining('Add a source or import a book'), 'local files after Settings');

      await tap(tester, find.text('Downloads'), 'Downloads');
      await waitForAny(tester, [
        find.text('No downloads yet'),
        find.text('No downloads'),
        find.text('Nothing is downloading'),
      ], 'empty Downloads screen');
      record('assert-visible', 'Downloads empty state');
      status = 'passed';
    } catch (_) {
      status = 'failed';
      saveEvidence();
      rethrow;
    } finally {
      saveEvidence();
    }
  });
}
