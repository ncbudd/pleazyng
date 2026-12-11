import 'dart:async';

import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../iptv/iptv_source_repository.dart';
import '../../../models/livetv_channel.dart';
import '../../../models/livetv_program.dart';
import '../../../providers/multi_server_provider.dart';
import '../../../screens/livetv/live_tv_server_iteration.dart';
import '../../../services/companion_remote/companion_remote_receiver.dart';
import '../../../utils/app_logger.dart';
import '../../../utils/formatters.dart';
import '../../../utils/live_tv_matching.dart';
import '../../core/livetv/ng_livetv_extras_model.dart';
import '../kit/ng_dialogs.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_rows.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_text_input.dart';
import '../theme/ng_tokens.dart';

/// Opens the guide search sheet (`dlg-13` pattern: the kit's right-hand sheet with a field on top and the matches
/// under it). Selecting a channel or a programme closes the sheet and hands it back, as Keith's did.
Future<void> showNgGuideSearch(
  BuildContext context, {
  required List<LiveTvChannel> channels,
  required NgGuideProgramLoader loadPrograms,
  required void Function(LiveTvChannel channel) onChannel,
  required void Function(LiveTvChannel channel, LiveTvProgram program) onProgram,
}) => showNgOverlay<void>(
  context,
  name: 'ltv-guide-search',
  motion: NgOverlayMotion.fromRight,
  dim: NgKit.sheetDim,
  builder: (_) =>
      NgGuideSearchSheet(channels: channels, loadPrograms: loadPrograms, onChannel: onChannel, onProgram: onProgram),
);

/// Loads the next 24 hours of programmes that sit on [channels] (matched once, earliest first); Keith loaded them in
/// the sheet itself.
typedef NgGuideProgramLoader = Future<List<NgGuideHit>> Function(bool Function() isCurrent);

/// The sheet: a field (OK opens the keyboard; a hardware keyboard types straight in), then Channels (title, call
/// sign or number contains the text) and Programs (from two letters; title or show title contains it, 30 at most).
class NgGuideSearchSheet extends StatefulWidget {
  const NgGuideSearchSheet({
    super.key,
    required this.channels,
    required this.loadPrograms,
    required this.onChannel,
    required this.onProgram,
    this.is24Hour,
  });

  final List<LiveTvChannel> channels;
  final NgGuideProgramLoader loadPrograms;
  final void Function(LiveTvChannel channel) onChannel;
  final void Function(LiveTvChannel channel, LiveTvProgram program) onProgram;
  final bool? is24Hour;

  @override
  State<NgGuideSearchSheet> createState() => _NgGuideSearchSheetState();
}

class _NgGuideSearchSheetState extends State<NgGuideSearchSheet> {
  static const _maxProgramResults = 30;
  static const _minProgramQueryLength = 2;

  final TextEditingController _controller = TextEditingController();
  List<NgGuideHit> _all = const [];
  bool _loadingPrograms = true;
  bool _closed = false;
  String _query = '';
  void Function(String? query)? _savedOnSearchAction;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onText);
    // While the sheet is open, companion-remote search queries land here (Keith's save and restore).
    final receiver = CompanionRemoteReceiver.instance;
    _savedOnSearchAction = receiver.onSearchAction;
    receiver.onSearchAction = _remoteQuery;
    unawaited(_load());
  }

  @override
  void dispose() {
    _closed = true;
    CompanionRemoteReceiver.instance.onSearchAction = _savedOnSearchAction;
    _savedOnSearchAction = null;
    _controller
      ..removeListener(_onText)
      ..dispose();
    super.dispose();
  }

  Future<void> _load() async {
    List<NgGuideHit> hits;
    try {
      hits = await widget.loadPrograms(() => !_closed);
    } on Object catch (error, stackTrace) {
      appLogger.e('Guide search: failed to load programs', error: error, stackTrace: stackTrace);
      hits = const [];
    }
    if (!mounted) return;
    setState(() {
      _all = hits;
      _loadingPrograms = false;
    });
  }

  void _onText() {
    final next = _controller.text.trim();
    if (next != _query) setState(() => _query = next);
  }

  void _remoteQuery(String? query) {
    if (mounted) _controller.text = query?.trim() ?? '';
  }

  Future<void> _openKeyboard() async {
    final text = await showNgInputDialog(
      context,
      title: t.liveTv.searchGuide,
      initial: _controller.text,
      placeholder: t.liveTv.searchHint,
      required: false,
    );
    if (!mounted || text == null) return;
    _controller.text = text;
  }

  List<LiveTvChannel> get _channelResults {
    final lower = _query.toLowerCase();
    if (lower.isEmpty) return widget.channels;
    return widget.channels
        .where(
          (c) =>
              (c.title?.toLowerCase().contains(lower) ?? false) ||
              (c.callSign?.toLowerCase().contains(lower) ?? false) ||
              (c.number?.toLowerCase().contains(lower) ?? false),
        )
        .toList();
  }

  List<NgGuideHit> get _programResults {
    final lower = _query.toLowerCase();
    if (lower.length < _minProgramQueryLength) return const [];
    return _all
        .where(
          (e) =>
              e.program.title.toLowerCase().contains(lower) ||
              (e.program.grandparentTitle?.toLowerCase().contains(lower) ?? false),
        )
        .take(_maxProgramResults)
        .toList();
  }

  void _pickChannel(LiveTvChannel channel) {
    Navigator.of(context).pop();
    widget.onChannel(channel);
  }

  void _pickProgram(NgGuideHit hit) {
    Navigator.of(context).pop();
    widget.onProgram(hit.channel, hit.program);
  }

  Widget _header(NgTokens tokens, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 12, 0, 4),
    child: Text(text, style: NgKit.text(13, 18, tokens.textSecondary, weight: FontWeight.w600)),
  );

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final d = t.ng.s3c.search;
    final is24 = widget.is24Hour ?? MediaQuery.alwaysUse24HourFormatOf(context);
    final channels = _channelResults;
    final programs = _programResults;
    final showPrograms = _query.length >= _minProgramQueryLength;
    final none = channels.isEmpty && programs.isEmpty && !(showPrograms && _loadingPrograms);
    return NgSheetFrame(
      title: t.liveTv.searchGuide,
      width: 460,
      listTop: 58,
      hints: [('OK', d.hintOk), (d.keyBack, d.hintBack)],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NgTextField(
            key: const ValueKey('ng-guide-search-field'),
            controller: _controller,
            placeholder: t.liveTv.searchHint,
            icon: 'search',
            autofocus: true,
            onOpenKeyboard: () => unawaited(_openKeyboard()),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: none
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(12, 16, 12, 0),
                    child: Text(
                      t.liveTv.searchNoResults(query: _query),
                      style: NgKit.text(14, 20, tokens.textSecondary, weight: FontWeight.w500),
                    ),
                  )
                : NgSheetList(
                    key: ValueKey('ng-guide-search-$_query'),
                    children: [
                      if (channels.isNotEmpty) ...[
                        _header(tokens, t.liveTv.channelsSection),
                        for (final c in channels)
                          NgRow(
                            key: ValueKey('ng-guide-ch-${c.key}'),
                            label: c.displayName,
                            caption: c.number == null ? null : t.liveTv.channelNumber(number: c.number!),
                            icon: 'live',
                            onPressed: () => _pickChannel(c),
                          ),
                      ],
                      if (showPrograms && (programs.isNotEmpty || _loadingPrograms)) ...[
                        _header(tokens, t.liveTv.programsSection),
                        if (_loadingPrograms)
                          Padding(
                            padding: const EdgeInsets.all(14),
                            child: const Align(alignment: Alignment.centerLeft, child: NgSpinnerMark(size: 18)),
                          )
                        else
                          for (final hit in programs)
                            NgRow(
                              key: ValueKey(
                                'ng-guide-pr-${hit.channel.key}-${hit.program.key}-${hit.program.beginsAt}',
                              ),
                              label: hit.program.displayTitle,
                              caption: toBulletedString([
                                hit.channel.displayName,
                                if (hit.program.startTime != null)
                                  '${formatRelativeDayLabel(hit.program.startTime!)} ${formatClockTime(hit.program.startTime!, is24Hour: is24)}',
                              ]),
                              icon: 'cal',
                              onPressed: () => _pickProgram(hit),
                            ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// Keith's loader: every Live TV server's EPG from an hour back to 24 hours ahead, plus the IPTV guide when any
/// channel comes from an IPTV source; each programme is matched to its channel once and finished ones dropped.
NgGuideProgramLoader appNgGuideLoader({
  required MultiServerProvider multiServer,
  required IptvSourceRepository repository,
  required String? profileId,
  required List<LiveTvChannel> channels,
}) => (isCurrent) async {
  final now = DateTime.now().toUtc();
  final from = now.subtract(const Duration(hours: 1));
  final to = now.add(const Duration(hours: 24));
  final fetched = <LiveTvProgram>[];
  await forEachLiveTvServer(
    multiServer,
    resolveClient: multiServer.getClientForServer,
    isCurrent: isCurrent,
    body: (client, serverInfo) async {
      fetched.addAll(await client.liveTv.fetchSchedule(from: from, to: to));
    },
    onError: (client, serverInfo, error, stackTrace) {
      appLogger.e(
        'Guide search: failed to load programs from server ${serverInfo.serverId}',
        error: error,
        stackTrace: stackTrace,
      );
    },
  );
  if (!isCurrent()) return const [];
  if (profileId != null && channels.any((c) => c.iptvSourceId != null)) {
    try {
      fetched.addAll(await repository.schedule(profileId, from, to));
    } on Object catch (error, stackTrace) {
      appLogger.e('Guide search: failed to load IPTV programmes', error: error, stackTrace: stackTrace);
    }
  }
  if (!isCurrent()) return const [];
  final nowEpoch = now.millisecondsSinceEpoch ~/ 1000;
  final resolved = <NgGuideHit>[];
  for (final program in fetched) {
    final endsAt = program.endsAt;
    if (endsAt != null && endsAt <= nowEpoch) continue;
    for (final channel in channels) {
      if (liveTvProgramMatchesChannel(program, channel)) {
        resolved.add((program: program, channel: channel));
        break;
      }
    }
  }
  resolved.sort((a, b) => (a.program.beginsAt ?? 0).compareTo(b.program.beginsAt ?? 0));
  return resolved;
};
