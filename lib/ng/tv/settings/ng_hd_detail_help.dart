import 'dart:async';

import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../models/video_backend.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_glyph.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_rows.dart';
import '../theme/ng_tokens.dart';

/// Keep help separately focusable so reading it never changes playback.
class NgHdDetailHelp extends StatelessWidget {
  const NgHdDetailHelp({super.key, required this.host, required this.exo});

  final VideoHost host;
  final bool exo;

  @override
  Widget build(BuildContext context) => NgRow(
    icon: 'help',
    label: t.ng.s3.set.playbackVideo.hdHelp,
    end: NgRowEnd.chevron(),
    onPressed: () => unawaited(showNgOverlay<void>(context, name: 'hd-detail-help', builder: _guide)),
  );

  Widget _guide(BuildContext context) {
    final p = t.ng.s3.set.playbackVideo;
    final tokens = NgTokens.of(context);
    final support = switch (host) {
      VideoHost.webos => p.hdLg,
      VideoHost.tizen => p.hdSamsung,
      _ => exo ? p.hdExo : p.hdMpv,
    };
    return NgCentered(
      child: NgDialogCard(
        title: p.hdHelp,
        width: 504,
        body: exo ? p.hdUpscaleHint : p.hdHint,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (icon, text) in [
              ('film', exo ? p.hdScaleHint : p.hdTry),
              ('info', support),
              ('play', p.hdWorks),
              ('eye', p.hdTip),
            ])
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    NgGlyph(icon, size: 20, color: tokens.accent),
                    const SizedBox(width: 12),
                    Expanded(child: Text(text, style: NgKit.text(14, 20, tokens.textPrimary))),
                  ],
                ),
              ),
          ],
        ),
        actions: [NgPill(label: t.common.close, autofocus: true, onPressed: () => Navigator.of(context).pop())],
      ),
    );
  }
}
