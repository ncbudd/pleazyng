import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Windows integration runner taps a Flutter button', (tester) async {
    final evidenceRoot = Platform.environment['PLEAZYNG_UIA_EVIDENCE'];
    final events = <String>[];
    var status = 'running';

    void saveReceipt() {
      if (evidenceRoot == null || evidenceRoot.isEmpty) return;
      final directory = Directory(evidenceRoot)..createSync(recursive: true);
      final receipt = {
        'source': Platform.environment['GITHUB_SHA'],
        'architecture': 'x64',
        'status': status,
        'events': events,
      };
      File(
        '${directory.path}${Platform.pathSeparator}integration-probe-receipt.json',
      ).writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(receipt)}\n', flush: true);
    }

    try {
      await tester.pumpWidget(const _ProbeApp());
      await tester.pumpAndSettle();
      expect(find.text('Probe button'), findsOneWidget);
      await tester.tap(find.text('Probe button'));
      await tester.pumpAndSettle();
      expect(find.text('Probe clicked'), findsOneWidget);
      events.add('tap and observe Probe clicked');
      status = 'passed';
    } catch (_) {
      status = 'failed';
      rethrow;
    } finally {
      saveReceipt();
    }
  });
}

class _ProbeApp extends StatefulWidget {
  const _ProbeApp();

  @override
  State<_ProbeApp> createState() => _ProbeAppState();
}

class _ProbeAppState extends State<_ProbeApp> {
  var _clicked = false;

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Scaffold(
      body: Center(
        child: TextButton(
          onPressed: () => setState(() => _clicked = true),
          child: Text(_clicked ? 'Probe clicked' : 'Probe button'),
        ),
      ),
    ),
  );
}
