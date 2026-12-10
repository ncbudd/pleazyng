import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../i18n/strings.g.dart';
import '../../../screens/iptv/iptv_picker_credit.dart';
import '../../../screens/settings/licenses_screen.dart';
import '../../../screens/settings/privacy_screen.dart';
import '../../../utils/app_version.dart';
import '../kit/ng_glyph.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_rows.dart';
import '../onboarding/ng_onb_page.dart';
import '../theme/ng_tokens.dart';

/// About (set-34): the mark 40, the name 20/26 and the version line at (428, 126); rows from y 186. Keith's
/// AboutScreen links and credits, as S3 rows and a small credit block under them.
class NgSettingsAbout extends StatelessWidget {
  const NgSettingsAbout({super.key});

  /// For goldens: the version shown instead of the platform's.
  @visibleForTesting
  static String? debugVersion;

  static final Future<AppVersion> _appVersion = AppVersion.current();

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final a = t.about;
    return FutureBuilder<AppVersion>(
      future: debugVersion == null ? _appVersion : null,
      builder: (context, snapshot) {
        final v = debugVersion ?? snapshot.data?.version;
        return ListView(
          padding: const EdgeInsets.only(bottom: 14),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
              child: Row(
                children: [
                  const NgBrandMark(size: 40),
                  const SizedBox(width: 14),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(ngAppName, style: NgKit.text(20, 26, tokens.textPrimary, weight: FontWeight.w700)),
                      Text(
                        v == null ? '' : a.versionLabel(version: v),
                        style: NgKit.text(13, 18, tokens.textTertiary, weight: FontWeight.w500),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            NgRow(
              label: a.openSourceLicenses,
              caption: a.viewLicensesDescription,
              end: NgRowEnd.chevron(),
              onPressed: () =>
                  unawaited(Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const LicensesScreen()))),
            ),
            const SizedBox(height: 2),
            NgRow(
              label: a.privacyPolicy,
              end: NgRowEnd.chevron(),
              onPressed: () =>
                  unawaited(Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PrivacyScreen()))),
            ),
            const SizedBox(height: 2),
            NgRow(
              label: a.featureComparison,
              end: NgRowEnd.custom(const NgGlyph('ext', size: 16)),
              onPressed: () => unawaited(
                launchUrl(Uri.https('plezyng.app', '/features.html'), mode: LaunchMode.externalApplication),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 22, 12, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(a.appDescription, style: NgKit.text(13, 18, tokens.textSecondary, weight: FontWeight.w500)),
                  const SizedBox(height: 6),
                  Text(a.traktAttribution, style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w500)),
                  const IptvPickerCredit(),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
