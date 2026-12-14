import 'dart:async';

import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../navigation/tv_screen_hooks.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_progress.dart';
import '../kit/ng_rows.dart';
import '../kit/ng_states.dart';
import '../theme/ng_tokens.dart';
import 'ng_player_extras.dart';

/// The remote stream picker as an NG page (ply-06) over his `RemoteStreamPickerScreen`: his streams and cloud files
/// become rows of [NgStreamPicker]; OK does what his row did (play, open the link, open the services page); hold
/// OK, Menu or Right lists the row's other actions (play on this device, play via debrid, choose a subtitle).
/// Loading, failed and empty lists show his buttons (retry, manage services, browse files).
Widget? ngStreamPicker(BuildContext context, TvStreamPickerRequest request) => NgStreamPage(request: request);

class NgStreamPage extends StatelessWidget {
  const NgStreamPage({super.key, required this.request});

  final TvStreamPickerRequest request;

  static final RegExp _resolution = RegExp(r'\b(2160p|4k|uhd|1080p|720p|576p|480p)\b', caseSensitive: false);
  static final RegExp _size = RegExp(r'(\d+(?:[.,]\d+)?[ ]?(?:GB|MB|TB))', caseSensitive: false);
  static final RegExp _sound = RegExp(
    r'(Atmos|TrueHD|DTS[- ]?HD(?:[ ]MA)?|DTS|DDP?\+?[ ]?\d\.\d|DD\+?|EAC3|E-AC-3|AC3|AAC|FLAC|Opus)(?:[ ]\d\.\d)?',
    caseSensitive: false,
  );

  /// The NG row for one of his streams. Add-ons describe streams in free text, so the resolution, sound and size
  /// are read out of it when they are there; the first word of the title is the resolution (the filter chips use it).
  static NgStreamOption option(TvStreamRow row) {
    final text = '${row.label}\n${row.description ?? ''}';
    final firstLine = row.label.split('\n').first.trim();
    var resolution = _resolution.firstMatch(text)?.group(1);
    if (resolution != null) {
      final lower = resolution.toLowerCase();
      resolution = (lower == '2160p' || lower == '4k' || lower == 'uhd') ? '4K' : lower;
    }
    final title = resolution != null && !firstLine.toLowerCase().startsWith(resolution.toLowerCase())
        ? '$resolution · $firstLine'
        : firstLine;
    final sound = _sound.firstMatch(text)?.group(0)?.trim() ?? '';
    final size = _size.firstMatch(text)?.group(1)?.replaceAll(',', '.').toUpperCase() ?? '';
    return NgStreamOption(
      id: row.id,
      title: title.isEmpty ? row.addonName : title,
      sound: sound,
      size: size,
      source: [row.addonName, ...row.notes].join(' · '),
      ready: row.ready,
    );
  }

  Future<void> _more(BuildContext context, TvStreamRow row) async {
    if (row.actions.isEmpty) return;
    await showNgOverlay<void>(
      context,
      name: 'ng-stream-more',
      dim: NgKit.sheetDim,
      motion: NgOverlayMotion.fromRight,
      builder: (_) => NgSheetFrame(
        title: row.label.split('\n').first,
        child: Builder(
          builder: (sheet) => NgSheetList(
            children: [
              for (var i = 0; i < row.actions.length; i++)
                NgRow(
                  key: ValueKey('ng-stream-action-$i'),
                  label: row.actions[i].label,
                  autofocus: i == 0,
                  onPressed: () {
                    Navigator.of(sheet).pop();
                    row.actions[i].onPressed();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _state(BuildContext context) {
    final r = request;
    if (r.loading) {
      return const Center(child: NgSpinner());
    }
    return Center(
      child: NgStateBlock(
        icon: r.failed ? 'cloud-off' : 'search',
        title: r.failed ? t.streaming.streamLookupFailed : t.streaming.noStreams,
        body: r.partial ? t.streaming.streamLookupPartial : null,
        kind: r.failed ? NgStateKind.error : NgStateKind.empty,
        actions: [
          for (var i = 0; i < r.stateActions.length; i++)
            NgPill(
              key: ValueKey('ng-stream-state-$i'),
              label: r.stateActions[i].label,
              autofocus: i == 0,
              onPressed: r.stateActions[i].onPressed,
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = request;
    final byId = {for (final row in r.rows) row.id: row};
    final ready = r.rows.where((row) => row.ready).length;
    final waiting = r.rows.length - ready;
    final subtitle = r.partial ? t.streaming.streamLookupPartial : '';
    return Scaffold(
      backgroundColor: NgTokens.of(context).base,
      body: r.loading || r.failed || r.rows.isEmpty
          ? _state(context)
          : NgStreamPicker(
              title: r.heading,
              subtitle: [
                '$ready ${NgExtrasStrings.ready.toLowerCase()}',
                if (waiting > 0) '$waiting ${NgExtrasStrings.notReady.toLowerCase()}',
                if (subtitle.isNotEmpty) subtitle,
              ].join(' · '),
              options: [for (final row in r.rows) option(row)],
              onPlay: (o) => byId[o.id]?.activate?.call(),
              onClose: () => Navigator.of(context).maybePop(),
              onMore: (o) {
                final row = byId[o.id];
                if (row != null) unawaited(_more(context, row));
              },
            ),
    );
  }
}
