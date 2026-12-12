import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/detail/ng_rating_sheet.dart';
import 'package:plezy/providers/trackers_provider.dart';
import 'package:provider/provider.dart';

/// A sheet in the root navigator still reads the providers of the screen that opened it (More, Rate was a
/// black screen: "TrackersProvider not found").
void main() {
  testWidgets('ngPresentSheet carries the opener providers into the root-navigator overlay', (tester) async {
    final trackers = TrackersProvider();
    // The providers sit BELOW the root navigator, as in the profile session.
    await tester.pumpWidget(
      MaterialApp(
        home: ChangeNotifierProvider<TrackersProvider>.value(
          value: trackers,
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => ngPresentSheet(
                context,
                (sheetContext) => Consumer<TrackersProvider>(builder: (_, t, _) => const Text('sheet-body')),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('sheet-body'), findsOneWidget);
  });
}
