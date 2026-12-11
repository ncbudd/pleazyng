import 'package:flutter/material.dart';

import '../../../../i18n/strings.g.dart';
import '../../../../navigation/tv_screen_hooks.dart';
import '../../kit/ng_buttons.dart';
import '../../kit/ng_kit_theme.dart';
import '../../kit/ng_rows.dart';
import '../../theme/ng_tokens.dart';
import '../ng_settings.dart';
import '../ng_settings_rows.dart';

/// My cloud files (set-39): the account line, then folders (with a chevron) before the videos (with their size).
/// OK opens a folder, which is a page of its own under this one ("Parent > Folder"), or plays the video. Keith's
/// screen keeps the listing, the paging and the playing; the board's Right menu (download, delete) is not built
/// because the provider screen has neither.
Widget? ngCloudFiles(BuildContext context, TvSettingsCloudFilesRequest r) {
  if (NgSettingsScope.maybeOf(context) == null) return null;
  return _CloudFiles(request: r);
}

class _CloudFiles extends StatelessWidget {
  const _CloudFiles({required this.request});

  final TvSettingsCloudFilesRequest request;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final s = t.ng.s3.set.cloud;
    Widget note(String text, {Color? color}) => Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      child: Text(text, style: NgKit.text(13, 18, color ?? tokens.textTertiary, weight: FontWeight.w500)),
    );
    final r = request;
    return NgSettingsPage(
      title: r.title,
      children: [
        note(r.account),
        if (r.loading)
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 24, 12, 8),
            child: Center(child: NgSpinnerMark(size: 22)),
          )
        else if (r.failed) ...[
          note(t.streaming.cloudLoadFailed, color: tokens.textSecondary),
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 10, 0, 6),
            child: NgPillRow(
              inset: 12,
              children: [
                NgPill(label: t.common.retry, onPressed: r.onRefresh),
                if (r.onManage != null) NgPill(label: t.streaming.manageConnections, onPressed: r.onManage),
              ],
            ),
          ),
        ] else if (r.empty) ...[
          note(t.streaming.cloudEmpty, color: tokens.textSecondary),
          if (r.onManage != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 10, 0, 6),
              child: NgPillRow(
                inset: 12,
                children: [NgPill(label: t.streaming.manageConnections, onPressed: r.onManage)],
              ),
            ),
        ] else ...[
          for (final item in r.items)
            NgRow(
              label: item.name,
              icon: item.isFolder ? 'folder' : 'film',
              end: item.busy
                  ? NgRowEnd.spinner()
                  : item.isFolder
                  ? NgRowEnd.chevron()
                  : NgRowEnd.value(item.sizeLabel ?? '', chevron: false),
              onPressed: item.busy ? null : () => r.onOpen(item.id),
            ),
          if (r.loadingMore)
            const Padding(
              padding: EdgeInsets.fromLTRB(12, 16, 12, 8),
              child: Center(child: NgSpinnerMark(size: 20)),
            )
          else if (r.hasMore)
            NgPageRow(
              label: r.moreFailed ? t.common.retry : t.fileSources.loadMore,
              enabled: r.onLoadMore != null,
              onPressed: r.onLoadMore,
            ),
        ],
        if (!r.loading && r.onRefresh != null && !r.failed) NgPageRow(label: s.refresh, onPressed: r.onRefresh),
        note(s.hint),
      ],
    );
  }
}
