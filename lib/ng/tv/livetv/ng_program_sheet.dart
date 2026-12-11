import 'dart:async';

import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_server_client.dart';
import '../../../models/media_subscription.dart';
import '../../../navigation/ui_hooks.dart';
import '../../../screens/livetv/livetv_recording_actions.dart';
import '../../../utils/app_logger.dart';
import '../../../utils/formatters.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_rows.dart';
import '../theme/ng_tokens.dart';

/// Installs on [UiHooks.programSheet]: the programme sheet (OK on a programme in the guide, On now, search) in the
/// kit's right-hand sheet. Keith builds every action and decides which apply (tune, catch-up, the IPTV recording
/// calls, the DVR client); this only draws them and asks the same recording questions he did.
bool ngProgramSheetPresenter(BuildContext context, ProgramSheetRequest request) {
  unawaited(
    showNgOverlay<void>(
      context,
      name: 'ltv-program-sheet',
      motion: NgOverlayMotion.fromRight,
      dim: NgKit.sheetDim,
      builder: (_) => NgProgramSheet(request: request),
    ),
  );
  return true;
}

/// The programme sheet itself: the title, "channel · 9:00 - 9:30 PM · 30 min", LIVE and premiere badges, the
/// summary, then one row per action.
class NgProgramSheet extends StatefulWidget {
  const NgProgramSheet({super.key, required this.request, this.is24Hour});

  final ProgramSheetRequest request;

  /// Forces the clock style; the media query decides otherwise.
  final bool? is24Hour;

  @override
  State<NgProgramSheet> createState() => _NgProgramSheetState();
}

class _NgProgramSheetState extends State<NgProgramSheet> {
  MediaSubscription? _existing;
  bool _checkedMapping = false;

  ProgramSheetRequest get _r => widget.request;

  bool get _canRecord {
    final client = _r.client;
    if (client == null || client.liveTvDvr == null) return false;
    final guid = _r.program.guid;
    return guid != null && guid.isNotEmpty;
  }

  @override
  void initState() {
    super.initState();
    if (_canRecord) {
      unawaited(_loadMapping());
    } else {
      _checkedMapping = true;
    }
  }

  /// Keith's Record / Manage decision: the rule key tagged on the airing, else the provider's mapping endpoint.
  Future<void> _loadMapping() async {
    final program = _r.program;
    final tagged = program.recordingRuleKey;
    if (tagged != null) {
      setState(() {
        _existing = MediaSubscription(key: tagged, title: program.grandparentTitle ?? program.title);
        _checkedMapping = true;
      });
      return;
    }
    final providerId = program.providerIdentifier;
    final ratingKey = program.ratingKey;
    final dvr = _r.client?.liveTvDvr;
    if (dvr == null || providerId == null || providerId.isEmpty || ratingKey == null || ratingKey.isEmpty) {
      setState(() => _checkedMapping = true);
      return;
    }
    try {
      final mapped = await dvr.fetchSubscriptionMapping(providerId: providerId, ratingKeys: [ratingKey]);
      final match = mapped.where((s) => s.key.isNotEmpty).firstOrNull;
      if (!mounted) return;
      setState(() {
        _existing = match;
        _checkedMapping = true;
      });
    } catch (e) {
      // 403 (no DVR access) or transient: treat as unscheduled.
      appLogger.d('Subscription mapping check failed: $e');
      if (mounted) setState(() => _checkedMapping = true);
    }
  }

  void _close() => Navigator.of(context).maybePop();

  List<_Action> _actions() {
    final program = _r.program;
    final client = _r.client;
    final out = <_Action>[];
    final future = (program.endsAt ?? 0) > DateTime.now().millisecondsSinceEpoch ~/ 1000;

    if (_r.onTuneChannel != null) {
      final live = program.isCurrentlyAiring;
      out.add(
        _Action(
          label: live ? t.common.play : t.liveTv.watchChannel,
          icon: live ? 'play' : 'live',
          run: () {
            _close();
            _r.onTuneChannel!();
          },
        ),
      );
    }
    if (_r.onCatchupProgram != null) {
      out.add(
        _Action(
          label: t.iptv.watchFromStart,
          icon: 'restart',
          run: () {
            _close();
            _r.onCatchupProgram!();
          },
        ),
      );
    }
    if (_r.onDispatcharrRecordProgram != null && future) {
      out.add(
        _Action(
          label: '${t.iptv.dispatcharr} · ${t.iptv.scheduleRecording}',
          icon: 'rec',
          run: () async {
            if (await _r.onDispatcharrRecordProgram!() && mounted) _close();
          },
        ),
      );
    }
    if (_r.onLocalIptvRecordProgram != null && future) {
      out.add(
        _Action(
          label: t.iptv.scheduleRecordingOnDevice,
          icon: 'rec',
          run: () async {
            if (await _r.onLocalIptvRecordProgram!() && mounted) _close();
          },
        ),
      );
    }
    if (_r.onLocalSeries case final series?) {
      out.add(
        _Action(
          label: t.liveTv.recordSeries,
          icon: 'refresh',
          run: () async {
            if (await series() && mounted) _close();
          },
        ),
      );
    }
    if (_canRecord && client != null && _checkedMapping) {
      final existing = _existing;
      if (existing != null) {
        out.add(
          _Action(
            label: t.liveTv.manageRecording,
            icon: 'rec',
            run: () async {
              final deleted = await confirmDeleteRule(context, client, existing);
              if (deleted && mounted) {
                _r.onRecordingStateChanged?.call(false);
                _close();
              }
            },
          ),
        );
      } else {
        out.add(
          _Action(
            label: t.liveTv.record,
            icon: 'rec',
            run: () async {
              final outcome = await recordProgram(context, client, program);
              if (!mounted) return;
              if (outcome == RecordOutcome.scheduled || outcome == RecordOutcome.alreadyScheduled) {
                _r.onRecordingStateChanged?.call(true);
                _close();
              }
            },
          ),
        );
      }
    }
    return out;
  }

  String _subtitle(BuildContext context) {
    final program = _r.program;
    final is24 = widget.is24Hour ?? MediaQuery.alwaysUse24HourFormatOf(context);
    return [
      if (_r.channel != null) _r.channel!.displayName,
      if (program.startTime != null && program.endTime != null)
        '${formatClockTime(program.startTime!, is24Hour: is24)} - ${formatClockTime(program.endTime!, is24Hour: is24)}',
      if (program.durationMinutes > 0) formatDurationTextual(program.durationMinutes * 60000),
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final program = _r.program;
    final summary = program.summary;
    final actions = _actions();
    return NgSheetFrame(
      title: program.displayTitle,
      subtitle: _subtitle(context),
      width: 420,
      listTop: 76,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (program.isCurrentlyAiring || program.premiere == true)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 0, 10),
              child: Row(
                children: [
                  if (program.isCurrentlyAiring) NgStatusBadge(t.liveTv.live, dot: true),
                  if (program.isCurrentlyAiring && program.premiere == true) const SizedBox(width: 6),
                  if (program.premiere == true) NgStatusBadge(t.liveTv.premiereBadge),
                ],
              ),
            ),
          if (summary != null && summary.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
              child: Text(
                summary,
                maxLines: 5,
                overflow: TextOverflow.ellipsis,
                style: NgKit.text(14, 20, tokens.textBody),
              ),
            ),
          Expanded(
            child: NgSheetList(
              children: [
                for (var i = 0; i < actions.length; i++)
                  NgRow(
                    key: ValueKey('ng-program-action-$i'),
                    label: actions[i].label,
                    icon: actions[i].icon,
                    autofocus: i == 0,
                    onPressed: () => unawaited(Future<void>.sync(actions[i].run)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Action {
  const _Action({required this.label, required this.icon, required this.run});

  final String label;
  final String icon;
  final FutureOr<void> Function() run;
}
