import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/tv/kit/ng_transient.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_routes.dart';
import 'package:plezy/utils/snackbar_helper.dart';

import '../../test_helpers/theme.dart';
import '../kit/kit_board.dart' show loadNgFonts;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNgFonts);
  tearDown(() => UiHooks.tvScreens = null);

  Future<BuildContext> mount(WidgetTester tester, {required bool host}) async {
    late BuildContext captured;
    final page = Scaffold(
      body: Builder(
        builder: (context) {
          captured = context;
          return const SizedBox.expand();
        },
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [testMonoTokens]),
        home: host ? NgToastHost(key: ngRootToastKey, raised: true, child: page) : page,
      ),
    );
    return captured;
  }

  testWidgets('with the TV front end every snack bar helper shows the NG toast, not the Material one', (tester) async {
    UiHooks.tvScreens = ngTvScreens;
    final context = await mount(tester, host: true);
    showSnackBar(context, 'Saved');
    await tester.pump();
    expect(find.byType(NgToastView), findsOneWidget);
    expect(find.text('Saved'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    showErrorSnackBar(context, 'Could not save');
    await tester.pump();
    expect(find.text('Could not save'), findsOneWidget);
    expect(find.text('Saved'), findsNothing, reason: 'a new toast replaces the old one');
    showGlobalSuccessSnackBar('Done');
    await tester.pump();
    expect(find.text('Done'), findsOneWidget);
    showMainSnackBar('Main');
    await tester.pump();
    expect(find.text('Main'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    await tester.pump(const Duration(seconds: 7));
    expect(find.byType(NgToastView), findsNothing, reason: 'it leaves by itself');
  });

  testWidgets('a long message stays on one line inside the screen', (tester) async {
    UiHooks.tvScreens = ngTvScreens;
    final context = await mount(tester, host: true);
    showErrorSnackBar(context, 'x' * 600);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(NgToastView)).width, lessThanOrEqualTo(960));
    await tester.pump(const Duration(seconds: 7));
  });

  testWidgets('without the TV front end, or without a host, the Material snack bar still shows', (tester) async {
    var context = await mount(tester, host: false);
    showSnackBar(context, 'Plain');
    await tester.pump();
    expect(find.byType(SnackBar), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));

    UiHooks.tvScreens = ngTvScreens;
    context = await mount(tester, host: false);
    showSnackBar(context, 'No host');
    await tester.pump();
    expect(find.byType(SnackBar), findsOneWidget, reason: 'no host, no toast: the fallback shows it');
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('the Material fallback is quiet when there is no messenger above', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    showSnackBar(context, 'Nobody home');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a toast without an action takes no focus', (tester) async {
    UiHooks.tvScreens = ngTvScreens;
    final context = await mount(tester, host: true);
    final before = FocusManager.instance.primaryFocus;
    showSnackBar(context, 'Saved');
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, before);
    await tester.pump(const Duration(seconds: 7));
  });
}
