import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../providers/download_provider.dart';
import '../../../services/orphan_download_cleanup_service.dart';
import '../../../utils/formatters.dart';
import '../../../utils/snackbar_helper.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_rows.dart';

/// His orphaned downloads cleanup (`reviewOrphanDownloads`) in the kit: a scan panel with the running count and a Cancel
/// row, then the list of files with Delete and Cancel rows, then his toasts for the result. The scan, the rescan before
/// deleting and every message are his.
Future<void> ngReviewOrphanDownloads(BuildContext context, DownloadProvider provider) async {
  final progress = ValueNotifier<int>(0);
  final navigator = Navigator.of(context, rootNavigator: true);
  var cancel = false;
  final route = NgOverlayRoute<void>(
    builder: (_) => _NgOrphanScan(progress: progress),
    dim: NgKit.dialogDim,
    name: 'ng-orphan-scan',
    motion: NgOverlayMotion.fromRight,
    dismissible: false,
  );
  unawaited(navigator.push<void>(route).then((_) => cancel = true));
  late final OrphanDownloadScan scan;
  try {
    scan = await provider.scanOrphanDownloads(
      onProgress: (count) => progress.value = count,
      cancelled: () => cancel || !context.mounted,
    );
  } finally {
    if (route.isActive) navigator.removeRoute(route);
    await route.completed;
    progress.dispose();
  }
  if (scan.failure == OrphanDownloadScanFailure.cancelled) return;
  if (!context.mounted) return;

  if (!scan.isComplete) {
    showAppSnackBar(context, t.downloads.orphanCleanupFailed);
    return;
  }
  if (scan.files.isEmpty) {
    showAppSnackBar(context, t.downloads.orphanCleanupNone);
    return;
  }

  final confirmed = await showNgOverlay<bool>(
    context,
    name: 'ng-orphan-review',
    dim: NgKit.sheetDim,
    motion: NgOverlayMotion.fromRight,
    builder: (_) => NgOrphanReview(scan: scan),
  );
  if (confirmed != true || !context.mounted) return;

  final result = await provider.deleteOrphanDownloads(scan);
  if (!context.mounted) return;
  if (result.deletedCount == 0 && result.skippedCount > 0) {
    showAppSnackBar(context, t.downloads.orphanCleanupChanged);
  } else if (result.deletedCount > 0) {
    showSuccessSnackBar(
      context,
      t.downloads.orphanCleanupComplete(
        count: result.deletedCount,
        size: ByteFormatter.formatBytes(result.deletedBytes),
      ),
    );
  } else {
    showAppSnackBar(context, t.downloads.orphanCleanupNone);
  }
}

class _NgOrphanScan extends StatelessWidget {
  const _NgOrphanScan({required this.progress});

  final ValueListenable<int> progress;

  @override
  Widget build(BuildContext context) {
    return NgSheetFrame(
      title: t.downloads.reviewOrphanFiles,
      hints: ngBackCloses(),
      child: NgSheetList(
        children: [
          ValueListenableBuilder<int>(
            valueListenable: progress,
            builder: (_, count, _) => NgRow(
              key: const ValueKey('ng-orphan-progress'),
              label: '$count',
              end: NgRowEnd.spinner(),
              onPressed: null,
            ),
          ),
          NgRow(
            key: const ValueKey('ng-orphan-cancel-scan'),
            label: t.common.cancel,
            autofocus: true,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}

/// The files found, each with its size; Cancel (first) or Delete answers.
class NgOrphanReview extends StatelessWidget {
  const NgOrphanReview({super.key, required this.scan});

  final OrphanDownloadScan scan;

  @override
  Widget build(BuildContext context) {
    return NgSheetFrame(
      title: t.downloads.orphanReviewTitle,
      subtitle: t.downloads.orphanReviewCount(
        count: scan.files.length,
        size: ByteFormatter.formatBytes(scan.totalBytes),
      ),
      width: 420,
      hints: ngBackCloses(),
      child: NgSheetList(
        children: [
          NgRow(
            key: const ValueKey('ng-orphan-cancel'),
            label: t.common.cancel,
            autofocus: true,
            onPressed: () => Navigator.of(context).pop(false),
          ),
          NgRow(
            key: const ValueKey('ng-orphan-delete'),
            label: t.downloads.orphanDeleteFiles(count: scan.files.length),
            icon: 'trash',
            destructive: true,
            onPressed: () => Navigator.of(context).pop(true),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Text(t.downloads.orphanReviewDescription, style: NgKit.text(13, 18, const Color(0x99F5F7FA))),
          ),
          for (var i = 0; i < scan.files.length; i++)
            NgRow(
              key: ValueKey('ng-orphan-file-$i'),
              label: scan.files[i].relativePath,
              small: true,
              end: NgRowEnd.value(ByteFormatter.formatBytes(scan.files[i].sizeBytes), chevron: false),
              onPressed: () {},
            ),
        ],
      ),
    );
  }
}
