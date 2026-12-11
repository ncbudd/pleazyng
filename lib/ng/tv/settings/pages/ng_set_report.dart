import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../../i18n/strings.g.dart';
import '../../../../navigation/tv_screen_hooks.dart';
import '../../kit/ng_buttons.dart';
import '../../kit/ng_kit_theme.dart';
import '../../theme/ng_tokens.dart';
import '../ng_settings.dart';
import '../ng_settings_rows.dart';

/// Report a problem (set-33): the instructions and three rows on the left (open the prefilled report, copy its
/// link, attach the activity log), the QR code for writing it on a phone on the right. Keith's screen builds the
/// report address and runs the actions; this paints them. The board's free-text field is not built: the report is
/// written on the GitHub page, so the app never holds the text.
Widget? ngIssueReport(BuildContext context, TvSettingsIssueReportRequest r) {
  if (NgSettingsScope.maybeOf(context) == null) return null;
  return _Report(request: r);
}

class _Report extends StatelessWidget {
  const _Report({required this.request});

  final TvSettingsIssueReportRequest request;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final s = t.ng.s3.set.report;
    final link = request.link;
    final logId = request.logId;
    Widget note(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: Text(text, style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w500)),
    );
    return NgSettingsPage(
      title: t.issueReport.title,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                      child: Text(t.issueReport.instructions, style: NgKit.text(14, 20, tokens.textBody)),
                    ),
                    NgPageRow(
                      label: t.issueReport.openDraft,
                      external: true,
                      enabled: request.onOpen != null,
                      onPressed: request.onOpen,
                    ),
                    NgPageRow(label: s.copyLink, enabled: request.onCopy != null, onPressed: request.onCopy),
                    NgPageRow(
                      label: ngSentenceCase(t.logs.uploadLogs),
                      caption: logId == null ? null : '${t.messages.logId}: $logId',
                      onPressed: request.onAttachLogs,
                    ),
                    note(t.issueReport.privacy),
                    note(t.issueReport.logPrivacy),
                  ],
                ),
              ),
              const SizedBox(width: 20),
              SizedBox(
                width: 216,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(s.phone, style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w600)),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xFFF5F7FA),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: SizedBox.square(
                          dimension: 192,
                          child: link == null
                              ? const Center(child: NgSpinnerMark(size: 24, color: Color(0xFF0E1014)))
                              : Semantics(
                                  label: t.issueReport.instructions,
                                  image: true,
                                  child: QrImageView(
                                    data: link,
                                    size: 192,
                                    version: QrVersions.auto,
                                    backgroundColor: const Color(0xFFF5F7FA),
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
