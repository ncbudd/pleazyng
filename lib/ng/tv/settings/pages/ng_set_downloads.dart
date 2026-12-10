import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../i18n/strings.g.dart';
import '../../../../models/transcode_quality_preset.dart';
import '../../../../providers/download_provider.dart';
import '../../../../providers/multi_server_provider.dart';
import '../../../../screens/downloads/downloads_screen.dart' show reviewOrphanDownloads;
import '../../../../screens/settings/settings_utils.dart' show guardSettingsOperation;
import '../../../../services/download_storage_service.dart';
import '../../../../services/file_picker_service.dart';
import '../../../../services/saf_storage_service.dart';
import '../../../../services/settings_service.dart';
import '../../../../utils/dialogs.dart';
import '../../../../utils/quality_preset_labels.dart';
import '../../../../utils/snackbar_helper.dart';
import '../../../../widgets/dialog_action_button.dart';
import '../../../../widgets/settings_builder.dart';
import '../ng_settings.dart';
import '../ng_settings_rows.dart';

/// Downloaded item count lives in [DownloadProvider], not synchronous [SettingsService] prefs.
String? ngSetDownloadsValue() => null;

/// Downloads (set-20).
class NgSetDownloads extends StatelessWidget {
  const NgSetDownloads({super.key});

  Future<void> _showLocationDialog(BuildContext context) async {
    final storageService = DownloadStorageService.instance;
    final isCustom = storageService.isUsingCustomPath();
    await showScopedDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(t.settings.downloads),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t.settings.downloadLocationDescription),
            const SizedBox(height: 16),
            FutureBuilder<String>(
              future: storageService.getCurrentDownloadPathDisplay(),
              builder: (context, snapshot) => Text(
                t.settings.currentPath(path: snapshot.data ?? '...'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
        actions: [
          if (isCustom)
            DialogActionButton(
              onPressed: () async {
                await _resetLocation(context);
                if (dialogContext.mounted) Navigator.pop(dialogContext);
              },
              label: t.settings.resetToDefault,
            ),
          DialogActionButton(onPressed: () => Navigator.pop(dialogContext), label: t.common.cancel),
          DialogActionButton(
            onPressed: () async {
              final changed = await _selectLocation(context);
              if (changed && dialogContext.mounted) Navigator.pop(dialogContext);
            },
            label: t.settings.selectFolder,
            isPrimary: true,
          ),
        ],
      ),
    );
  }

  Future<bool> _selectLocation(BuildContext context) async {
    final changed = await guardSettingsOperation<bool, DownloadStorageException>(
      context,
      operation: 'Download directory selection',
      body: () async {
        String? selectedPath;
        var pathType = 'file';
        if (Platform.isAndroid) {
          final safStorage = SafStorageService.instance;
          if (!safStorage.supportsDirectoryPicker) {
            showErrorSnackBar(context, t.settings.downloadLocationPickerUnavailable);
            return false;
          }
          selectedPath = await safStorage.pickDirectory();
          if (!context.mounted) return false;
          if (selectedPath != null) pathType = 'saf';
        } else {
          selectedPath = await FilePickerService.instance.getDirectoryPath(dialogTitle: t.settings.selectFolder);
          if (!context.mounted) return false;
        }
        if (selectedPath == null) return false;
        final downloads = context.read<DownloadProvider?>();
        if (downloads == null) return false;
        await downloads.setDownloadLocation(path: selectedPath, pathType: pathType);
        if (!context.mounted) return false;
        showSuccessSnackBar(context, t.settings.downloadLocationChanged);
        return true;
      },
    );
    return changed ?? false;
  }

  Future<void> _resetLocation(BuildContext context) async {
    final downloads = context.read<DownloadProvider?>();
    if (downloads == null) return;
    await downloads.resetDownloadLocation();
    if (context.mounted) showAppSnackBar(context, t.settings.downloadLocationReset);
  }

  Future<void> _syncContinueWatching(BuildContext context) async {
    final downloads = context.read<DownloadProvider?>();
    final serverManager = context.read<MultiServerProvider?>()?.serverManager;
    if (downloads == null || serverManager == null) return;
    await downloads.syncContinueWatchingRulesWithSetting(serverManager);
    await downloads.reconcileNow(serverManager);
  }

  @override
  Widget build(BuildContext context) {
    final d = t.ng.s3.set.downloads;
    final downloads = context.watch<DownloadProvider?>();
    return NgSettingsPage(
      title: d.title,
      children: [
        NgPrefChoice<TranscodeQualityPreset>(
          pref: SettingsService.downloadQualityPreset,
          label: t.settings.downloadQuality,
          options: [for (final p in TranscodeQualityPreset.displayOrder) (p, qualityPresetLabel(p))],
        ),
        SettingsBuilder(
          prefs: [SettingsService.customDownloadPath, SettingsService.customDownloadPathType],
          builder: (context) => FutureBuilder<String>(
            future: DownloadStorageService.instance.getCurrentDownloadPathDisplay(),
            builder: (context, snapshot) => NgPageRow(
              label: d.saveTo,
              value: snapshot.data,
              enabled: !Platform.isIOS,
              chevron: true,
              onPressed: () => unawaited(_showLocationDialog(context)),
            ),
          ),
        ),
        NgPrefSwitch(pref: SettingsService.downloadOnWifiOnly, label: d.wifiOrCableOnly),
        NgPrefChoice<bool>(
          pref: SettingsService.autoDownloadContinueWatching,
          label: d.autoGetNext,
          options: [(true, t.ng.s3.set.on), (false, t.ng.s3.set.off)],
          onChanged: (_) => _syncContinueWatching(context),
        ),
        NgPrefSwitch(pref: SettingsService.autoRemoveWatchedDownloads, label: d.deleteAfterWatching),
        NgPageRow(
          label: d.lookForLeftoverFiles,
          enabled: downloads != null && downloads.canReviewOrphanDownloads,
          onPressed: downloads == null ? null : () => unawaited(reviewOrphanDownloads(context, downloads)),
        ),
      ],
    );
  }
}
