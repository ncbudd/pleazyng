import 'dart:async';

import 'package:flutter/foundation.dart' show LicenseRegistry;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../i18n/strings.g.dart';
import '../../../screens/iptv/iptv_picker_credit.dart';
import '../../../screens/settings/licenses_screen.dart';
import '../../../screens/settings/privacy_screen.dart';
import '../../../services/supporter/supporter_mode.dart';
import '../../../services/supporter/supporter_service.dart';
import '../../../services/update_service.dart';
import '../../../utils/app_version.dart';
import '../../../utils/snackbar_helper.dart';
import '../../../utils/update_dialog.dart';
import '../../../widgets/supporter_sheet.dart';
import '../kit/ng_glyph.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_rows.dart';
import 'ng_settings.dart';
import 'ng_settings_rows.dart';
import '../onboarding/ng_onb_page.dart';
import '../theme/ng_tokens.dart';

/// About (set-34): the mark 40, the name 20/26 and the version line (with the update state once checked); rows:
/// Check for an update, Supporter (store builds), Open-source licences with their count, Privacy, Credits (a
/// sub-page with the description and attributions) and the feature comparison link.
class NgSettingsAbout extends StatefulWidget {
  const NgSettingsAbout({super.key});

  /// For goldens: the version shown instead of the platform's.
  @visibleForTesting
  static String? debugVersion;

  /// For goldens: the licence count shown instead of the registry's.
  @visibleForTesting
  static int? debugLicenseCount;

  static final Future<AppVersion> _appVersion = AppVersion.current();
  static Future<int>? _licenseCount;

  static Future<int> _countLicenses() => _licenseCount ??= LicenseRegistry.licenses
      .fold<Set<String>>(<String>{}, (names, entry) => names..addAll(entry.packages))
      .then((names) => names.length);

  @override
  State<NgSettingsAbout> createState() => _NgSettingsAboutState();
}

class _NgSettingsAboutState extends State<NgSettingsAbout> {
  bool _checking = false;
  Map<String, dynamic>? _updateInfo;
  bool _checked = false;

  bool get _hasUpdate => _updateInfo != null && _updateInfo!['hasUpdate'] == true;

  Future<void> _check() async {
    if (UpdateService.useNativeUpdater) {
      unawaited(UpdateService.checkForUpdatesNative(inBackground: false));
      return;
    }
    if (_hasUpdate) {
      unawaited(
        showUpdateAvailableDialog(
          context,
          _updateInfo!,
          title: t.settings.updateAvailable,
          dismissLabel: t.common.close,
        ),
      );
      return;
    }
    setState(() => _checking = true);
    try {
      final info = await UpdateService.checkForUpdates();
      if (!mounted) return;
      setState(() {
        _updateInfo = info;
        _checking = false;
        _checked = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _checking = false);
      showErrorSnackBar(context, t.update.checkFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final a = t.about;
    final s = t.ng.s3.set.about;
    final supporter = supporterBuildMode == SupporterMode.iap ? context.watch<SupporterService?>() : null;
    final update = _checking
        ? s.checking
        : _hasUpdate
        ? s.updateAvailable
        : _checked
        ? s.upToDate
        : null;
    return FutureBuilder<AppVersion>(
      future: NgSettingsAbout.debugVersion == null ? NgSettingsAbout._appVersion : null,
      builder: (context, snapshot) {
        final v = NgSettingsAbout.debugVersion ?? snapshot.data?.version;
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
                        v == null ? '' : [a.versionLabel(version: v), ?update].join(' \u00B7 '),
                        style: NgKit.text(13, 18, tokens.textTertiary, weight: FontWeight.w500),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (UpdateService.isUpdateCheckAvailable) ...[
              NgPageRow(
                label: s.checkForUpdate,
                value: _checking ? s.checking : null,
                onPressed: _checking ? null : () => unawaited(_check()),
              ),
              const SizedBox(height: 2),
            ],
            if (supporter != null) ...[
              NgPageRow(
                label: s.supporter,
                value: supporter.hasLifetimeUnlock ? s.thankYou : null,
                chevron: !supporter.hasLifetimeUnlock,
                onPressed: () => unawaited(showSupporterSheet(context)),
              ),
              const SizedBox(height: 2),
            ],
            FutureBuilder<int>(
              future: NgSettingsAbout.debugLicenseCount != null
                  ? Future.value(NgSettingsAbout.debugLicenseCount)
                  : NgSettingsAbout._countLicenses(),
              builder: (context, count) => NgPageRow(
                label: s.licences,
                value: count.data?.toString(),
                chevron: true,
                onPressed: () =>
                    unawaited(Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const LicensesScreen()))),
              ),
            ),
            const SizedBox(height: 2),
            NgPageRow(
              label: s.privacy,
              chevron: true,
              onPressed: () =>
                  unawaited(Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PrivacyScreen()))),
            ),
            const SizedBox(height: 2),
            NgPageRow(
              label: s.credits,
              page: (_) => NgSettingsPage(
                title: s.credits,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          a.appDescription,
                          style: NgKit.text(13, 18, tokens.textSecondary, weight: FontWeight.w500),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          a.traktAttribution,
                          style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w500),
                        ),
                        const IptvPickerCredit(),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 2),
            NgRow(
              label: a.featureComparison,
              end: NgRowEnd.custom(const NgGlyph('ext', size: 16)),
              onPressed: () => unawaited(
                launchUrl(Uri.https('plezyng.app', '/features.html'), mode: LaunchMode.externalApplication),
              ),
            ),
          ],
        );
      },
    );
  }
}
