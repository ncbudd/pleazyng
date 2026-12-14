import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/debug/ng_legacy_detector.dart';

class _OldScreen extends StatelessWidget {
  const _OldScreen();

  @override
  Widget build(BuildContext context) => const Scaffold(body: Text('old'));
}

class _SortSheet extends StatelessWidget {
  const _SortSheet();

  @override
  Widget build(BuildContext context) => const AlertDialog(content: Text('sort'));
}

class UpstreamPage extends StatelessWidget {
  const UpstreamPage({super.key});

  @override
  Widget build(BuildContext context) => const Scaffold(body: Text('upstream'));
}

void main() {
  testWidgets('routes and dialogs without an NgSurface get a tag; NG ones do not', (tester) async {
    final observer = NgLegacyObserver();
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        navigatorObservers: [observer],
        builder: (context, child) => NgLegacyRouteTags(observer: observer, child: child!),
        home: const NgSurface(
          name: 'shell',
          child: Scaffold(body: Text('ng')),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(NgLegacyTag), findsNothing, reason: 'the NG home is not legacy');

    unawaited(navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => const UpstreamPage())));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('LEGACY route UpstreamPage'), findsOneWidget);

    unawaited(showDialog<void>(context: navigator.currentContext!, builder: (_) => const _SortSheet()));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('LEGACY dialog _SortSheet'), findsOneWidget, reason: 'the dialog is tagged with its source class');
    expect(find.text('LEGACY route UpstreamPage'), findsOneWidget, reason: 'and the page under it still is');

    navigator.currentState!.pop();
    navigator.currentState!.pop();
    unawaited(
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const NgSurface(name: 'page', child: _OldScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(NgLegacyTag), findsNothing, reason: 'a route built from lib/ng is not legacy');
  });
}
