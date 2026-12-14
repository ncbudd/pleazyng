import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../i18n/strings.g.dart';
import '../../../../navigation/tv_screen_hooks.dart';
import '../../kit/ng_buttons.dart';
import '../../kit/ng_kit_theme.dart';
import '../../kit/ng_overlays.dart';
import '../../kit/ng_rows.dart';
import '../../theme/ng_tokens.dart';
import '../ng_settings.dart';

/// Activity log (set-32): filter pills, Send and Clear, then the newest entries as time, a level dot and the
/// message; OK opens the whole entry. Copy, Save to a file and Refresh sit in a small row under the filters. Keith's
/// screen keeps the log buffer and runs upload, copy, save and clear; this paints it.
Widget? ngLogs(BuildContext context, TvSettingsLogsRequest r) {
  if (NgSettingsScope.maybeOf(context) == null) return null;
  return _Logs(request: r);
}

/// The most entries the page lists (newest first); Copy, Save and Send always carry the whole log.
const int ngLogsShown = 200;

enum _Filter { everything, warnings, errors }

/// "9:01:14 PM" (or 24 hour when the device uses it).
String _clock(BuildContext context, DateTime time) {
  final l10n = MaterialLocalizations.of(context);
  final h24 = MediaQuery.maybeAlwaysUse24HourFormatOf(context) ?? false;
  String two(int v) => v.toString().padLeft(2, '0');
  if (h24) return '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
  final hour = (time.hour + 11) % 12 + 1;
  final mark = time.hour < 12 ? l10n.anteMeridiemAbbreviation : l10n.postMeridiemAbbreviation;
  return '$hour:${two(time.minute)}:${two(time.second)} $mark';
}

class _Logs extends StatefulWidget {
  const _Logs({required this.request});

  final TvSettingsLogsRequest request;

  @override
  State<_Logs> createState() => _LogsState();
}

class _LogsState extends State<_Logs> {
  _Filter _filter = _Filter.everything;

  TvSettingsLogsRequest get request => widget.request;

  Iterable<TvSettingsLogEntry> get _shown => request.entries.where(
    (e) => switch (_filter) {
      _Filter.everything => true,
      _Filter.warnings => e.level >= 1,
      _Filter.errors => e.level >= 2,
    },
  );

  Future<void> _open(BuildContext context, {required String title, required String text}) {
    final s = t.ng.s3.set.logs;
    final tokens = NgTokens.of(context);
    return showNgOverlay<void>(
      context,
      name: 'dlg-log-entry',
      builder: (context) => NgCentered(
        child: NgDialogCard(
          title: title,
          width: 640,
          content: Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              text,
              maxLines: 14,
              overflow: TextOverflow.ellipsis,
              style: NgKit.text(13, 18, tokens.textBody),
            ),
          ),
          actions: [NgPill(label: s.close, autofocus: true, onPressed: () => Navigator.of(context).pop())],
        ),
      ),
    );
  }

  Widget _filterPill(_Filter filter, String label) => NgPill(
    label: label,
    chosen: _filter == filter,
    icon: _filter == filter ? 'check' : null,
    onPressed: () => setState(() => _filter = filter),
  );

  @override
  Widget build(BuildContext context) {
    final s = t.ng.s3.set.logs;
    final tokens = NgTokens.of(context);
    final shown = _shown.toList();
    final startup = request.startupFailure;
    final deviceInfo = request.deviceInfo;
    return NgSettingsPage(
      title: s.title,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 4, 0, 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Wrap(
                    spacing: ngPillGap,
                    runSpacing: 8,
                    children: [
                      _filterPill(_Filter.everything, s.everything),
                      _filterPill(_Filter.warnings, s.warnings),
                      _filterPill(_Filter.errors, s.errors),
                    ],
                  ),
                ),
              ),
              Wrap(
                spacing: ngPillGap,
                runSpacing: 8,
                children: [
                  NgPill(label: s.send, icon: 'send', onPressed: request.onUpload),
                  NgPill(label: s.clear, icon: 'trash', onPressed: request.onClear),
                ],
              ),
              const SizedBox(width: 12),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 0, 0, 6),
          child: NgPillRow(
            inset: 12,
            children: [
              NgPill(label: s.copy, small: true, onPressed: request.onCopy),
              NgPill(label: s.save, small: true, onPressed: request.onSave),
              NgPill(label: s.refresh, small: true, onPressed: request.onRefresh),
            ],
          ),
        ),
        if (startup != null)
          NgRow(
            label: s.previousStart,
            onPressed: () => unawaited(_open(context, title: s.previousStart, text: startup)),
          ),
        if (deviceInfo.isNotEmpty)
          NgRow(
            label: s.deviceInfo,
            caption: deviceInfo.split('\n').first,
            onPressed: () => unawaited(_open(context, title: s.deviceInfo, text: deviceInfo)),
          ),
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
            child: Text(s.empty, style: NgKit.text(14, 20, tokens.textSecondary, weight: FontWeight.w500)),
          ),
        for (final entry in shown.take(ngLogsShown))
          NgRow(
            label: entry.message,
            leading: SizedBox(
              width: 96,
              child: Text(
                _clock(context, entry.time),
                maxLines: 1,
                style: NgKit.text(13, 18, tokens.textSecondary, weight: FontWeight.w500, tabular: true),
              ),
            ),
            end: NgRowEnd.custom(
              DecoratedBox(
                decoration: BoxDecoration(
                  color: switch (entry.level) {
                    2 => NgKit.error,
                    1 => NgKit.warning,
                    _ => tokens.textTertiary,
                  },
                  shape: BoxShape.circle,
                ),
                child: const SizedBox(width: 9, height: 9),
              ),
            ),
            onPressed: () => unawaited(
              _open(context, title: _clock(context, entry.time), text: [entry.message, ?entry.detail].join('\n')),
            ),
          ),
        if (shown.length > ngLogsShown)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Text(
              s.newestOnly(n: ngLogsShown),
              style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w500),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Text(s.hint, style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w500)),
        ),
      ],
    );
  }
}
