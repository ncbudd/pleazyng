import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../navigation/ui_hooks.dart';
import '../../../screens/auth/plex_pin_auth_flow.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_progress.dart';
import '../theme/ng_tokens.dart';
import 'ng_onb_page.dart';
import 'ng_plex_link.dart';
import 'ng_profiles.dart';
import 'ng_welcome.dart';

/// The S3 sign-in hooks (onb-01 to onb-04) for the auth screen's TV layout.
///
/// The auth screen hands the frame either the Plex flow (whose choices and link wait come back through
/// [buildS3TvAuthChoices] and [buildS3PlexPinWait] as full pages) or its "signing in" progress, which the frame
/// replaces with [NgSigningIn]. The flow lays its builder out in a min-height column with its own error text
/// under it, so the frame lets the column run past the screen and clips it: only the page shows.
Widget buildS3TvAuthFrame(BuildContext context, Widget body) {
  if (body is! PlexPinAuthFlow) return const NgSigningIn();
  return SizedBox.expand(
    child: ClipRect(
      child: OverflowBox(alignment: Alignment.topCenter, minHeight: 0, maxHeight: double.infinity, child: body),
    ),
  );
}

/// The welcome page (onb-01) from the auth screen's choices.
Widget buildS3TvAuthChoices(BuildContext context, List<TvAuthChoice> choices, String? error) {
  final mapped = ngWelcomeChoices(context, choices);
  return _screenSized(
    context,
    NgWelcome(choices: mapped.rows, privacy: mapped.privacy, error: error == null || error.isEmpty ? null : error),
  );
}

/// The Plex link page (onb-02 to onb-04) from the flow's wait.
Widget buildS3PlexPinWait(BuildContext context, PlexPinWaitRequest request) =>
    _screenSized(context, NgPlexLink.fromRequest(request));

/// The PIN panel (onb-11, onb-12) for the app's PIN prompt. The parental controls prompt passes its title as
/// the name; it is shown as the title then, not as "Enter …'s PIN".
/// True while the Settings lock page is up: the PIN panel then reads "Settings PIN" with a lock mark (set-26).
bool ngPinForSettings = false;

Future<String?> buildS3PinEntry(BuildContext context, String userName, String? errorMessage) {
  final promptTitle =
      userName == t.parentalControls.pinEntryTitle ||
      userName == t.profiles.setPinTitle ||
      userName == t.profiles.confirmPinTitle;
  if (ngPinForSettings && !promptTitle) {
    return showNgPinEntry(context, userName, error: errorMessage, title: t.ng.s3.set.pinTitle, lock: true);
  }
  return showNgPinEntry(
    context,
    userName,
    error: errorMessage,
    title: promptTitle ? userName : null,
    lock: promptTitle,
  );
}

Widget _screenSized(BuildContext context, Widget page) =>
    SizedBox.fromSize(size: MediaQuery.sizeOf(context), child: page);

/// Signing in after the code was accepted: the large mark and name and a spinner line. Nothing is focusable.
class NgSigningIn extends StatelessWidget {
  const NgSigningIn({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return NgOnbPage(
      name: 'onb-signing-in',
      brand: false,
      clock: false,
      children: [
        Positioned(left: 48, top: 224, child: const NgBigBrand()),
        Positioned(
          left: 48,
          top: 290,
          child: NgBusyLine(
            text: t.auth.waitingForAuth,
            size: 20,
            gap: 10,
            style: NgKit.text(14, 20, tokens.textSecondary, weight: FontWeight.w500),
          ),
        ),
      ],
    );
  }
}
