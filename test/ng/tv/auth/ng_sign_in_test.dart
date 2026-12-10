import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/tv/auth/ng_sign_in.dart';
import 'package:plezy/ng/tv/widgets/ng_surfaces.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../harness/ng_tv_harness.dart';

void main() {
  testWidgets('the choices fit the safe area, Plex has focus first and OK presses it', (tester) async {
    var plex = 0;
    var jellyfin = 0;
    final choices = [
      TvAuthChoice(label: 'Sign in with Plex', primary: true, onPressed: () => plex++),
      TvAuthChoice(label: 'Connect to Jellyfin', onPressed: () => jellyfin++),
      for (final label in ['Connect to Emby', 'Connect to a Plex server', 'Use files'])
        TvAuthChoice(label: label, onPressed: () {}),
      TvAuthChoice(label: 'Privacy policy', quiet: true, onPressed: () {}),
    ];
    await pumpNgTv(
      tester,
      NgSignInFrame(
        body: NgSignInChoices(choices: choices, error: 'Something went wrong'),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'no overflow');

    final safe = const Rect.fromLTRB(
      NgSignInLayout.safeX,
      NgSignInLayout.safeY,
      960 - NgSignInLayout.safeX,
      540 - NgSignInLayout.safeY,
    );
    for (final label in [...choices.map((c) => c.label), 'Something went wrong', 'PleazyNG']) {
      final rect = tester.getRect(find.text(label));
      expect(safe.contains(rect.topLeft) && safe.contains(rect.bottomRight), isTrue, reason: '$label inside $safe');
    }

    final rows = tester.widgetList<NgListRow>(find.byType(NgListRow)).toList();
    expect(rows.first.focused, isTrue, reason: 'Plex has focus first');
    await pressKey(tester, LogicalKeyboardKey.select);
    expect(plex, 1);
    await pressKey(tester, LogicalKeyboardKey.arrowDown);
    await pressKey(tester, LogicalKeyboardKey.enter);
    expect(jellyfin, 1, reason: 'Down then OK presses the next way');
  });

  testWidgets('the Plex wait shows the link step, the big code, the QR and Retry/Cancel pills', (tester) async {
    var retry = 0;
    var cancel = 0;
    await pumpNgTv(
      tester,
      NgSignInFrame(
        body: NgPlexLinkWait(
          request: PlexPinWaitRequest(
            code: 'ab12',
            authUrl: 'https://app.plex.tv/auth#?code=ab12',
            onRetry: () => retry++,
            onCancel: () => cancel++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'no overflow');
    expect(find.text('AB12'), findsOneWidget);
    expect(find.text('Go to plex.tv/link and enter this code'), findsOneWidget);
    expect(find.byType(QrImageView), findsOneWidget);

    final code = tester.getRect(find.text('AB12'));
    final qr = tester.getRect(find.byType(QrImageView));
    expect(code.right < qr.left, isTrue, reason: 'code on the left, QR on the right');
    final pills = tester.widgetList<NgPillButton>(find.byType(NgPillButton)).toList();
    expect(pills.map((p) => p.label), ['Retry', 'Cancel']);
    for (final pill in find.byType(NgPillButton).evaluate()) {
      final rect = tester.getRect(find.byWidget(pill.widget));
      expect(rect.bottom <= 540 - NgSignInLayout.safeY && rect.top >= NgSignInLayout.safeY, isTrue);
    }
    expect(pills.first.focused, isTrue, reason: 'Retry has focus first');
    await pressKey(tester, LogicalKeyboardKey.arrowRight);
    await pressKey(tester, LogicalKeyboardKey.select);
    expect(cancel, 1);
    expect(retry, 0);
  });
}
