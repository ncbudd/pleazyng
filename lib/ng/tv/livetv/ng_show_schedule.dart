import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../i18n/locale_preferences.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/ids.dart';
import '../../../media/media_server_client.dart';
import '../../../models/livetv_channel.dart';
import '../../../models/livetv_program.dart';
import '../../../providers/multi_server_provider.dart';
import '../../../screens/livetv/live_tv_actions_mixin.dart';
import '../../../screens/livetv/livetv_recording_actions.dart';
import '../../../utils/formatters.dart';
import '../../../widgets/system_clock.dart';
import '../../core/livetv/ng_livetv_extras_model.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_rows.dart';
import '../kit/ng_states.dart';
import '../theme/ng_tokens.dart';

/// How far ahead Keith's show schedule looks (his query: an hour back to 48 hours ahead).
const int ngShowScheduleDays = 2;

/// The show schedule page of `liv-04` (air times): the show's title, "every showing in the next N days", the
/// showings grouped by day with a record switch each, and a series panel. OK on a showing records or cancels it
/// (Keith's record options sheet, or his delete-rule confirm) when the show can be recorded, else does what his tap
/// did (watch it if it is on, else the programme sheet); Hold OK always opens the programme sheet. The panel's
/// "Record show" is his app-bar action.
class NgShowSchedulePage extends StatefulWidget {
  const NgShowSchedulePage({super.key, required this.source, this.showClock = true, this.clockNow = DateTime.now});

  final NgShowScheduleSource source;
  final bool showClock;

  /// The clock's time source; tests pin it.
  final DateTime Function() clockNow;

  @override
  State<NgShowSchedulePage> createState() => _NgShowSchedulePageState();
}

class _NgShowSchedulePageState extends State<NgShowSchedulePage> {
  final FocusNode _panelNode = FocusNode(debugLabel: 'show-schedule-panel');

  @override
  void initState() {
    super.initState();
    widget.source.addListener(_changed);
    unawaited(widget.source.load());
  }

  @override
  void dispose() {
    widget.source.removeListener(_changed);
    _panelNode.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  bool _airing(LiveTvProgram p) {
    final now = widget.clockNow().millisecondsSinceEpoch ~/ 1000;
    final s = p.beginsAt;
    final e = p.endsAt;
    return s != null && e != null && s <= now && now < e;
  }

  String _dayLabel(DateTime day) {
    final now = widget.clockNow();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(day.year, day.month, day.day);
    if (target == today) return t.liveTv.today;
    if (target == DateTime(today.year, today.month, today.day + 1)) return t.liveTv.tomorrow;
    return DateFormat('EEEE', LocalePreferences.formattingLocaleName).format(target);
  }

  String _range(LiveTvProgram p, bool is24) {
    final s = p.startTime;
    final e = p.endTime;
    if (s == null) return p.title;
    final start = formatClockTime(s, is24Hour: is24);
    return e == null
        ? start
        : t.ng.s3c.airTimes.range(
            from: start,
            to: formatClockTime(e, is24Hour: is24),
          );
  }

  Widget _row(NgTokens tokens, LiveTvProgram p, bool is24, {required bool first}) {
    final source = widget.source;
    final d = t.ng.s3c.airTimes;
    final channel = source.channelFor(p);
    final recordable = source.canRecord(p);
    final scheduled = source.isScheduled(p);
    final episode = (p.parentIndex != null && p.index != null) ? 'S${p.parentIndex} · E${p.index} — ${p.title}' : null;
    final caption = [
      ?episode,
      if (p.premiere == true) d.isNew,
      if (_airing(p)) d.onNow,
      if (scheduled) d.willRecord,
    ].join(' · ');
    final label = [_range(p, is24), ?channel?.displayName].join(' · ');
    return NgRow(
      key: ValueKey('ng-show-${p.key ?? p.beginsAt}'),
      autofocus: first,
      label: label,
      caption: caption.isEmpty ? null : caption,
      height: 54,
      end: recordable ? NgRowEnd.toggle(scheduled) : NgRowEnd.chevron(),
      onPressed: () => recordable && !scheduled ? unawaited(source.toggle(context, p)) : source.open(context, p),
      onMenu: () => source.sheet(context, p),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final source = widget.source;
    final d = t.ng.s3c.airTimes;
    final is24 = MediaQuery.alwaysUse24HourFormatOf(context);
    final children = <Widget>[];
    DateTime? day;
    var first = true;
    final sorted = [...source.programs]..sort((a, b) => (a.beginsAt ?? 0).compareTo(b.beginsAt ?? 0));
    for (final p in sorted) {
      final start = p.startTime;
      if (start != null) {
        final d0 = DateTime(start.year, start.month, start.day);
        if (day != d0) {
          day = d0;
          children.add(
            Padding(
              padding: EdgeInsets.only(left: 12, top: children.isEmpty ? 0 : 14, bottom: 4),
              child: Text(_dayLabel(d0), style: NgKit.text(13, 18, tokens.textSecondary, weight: FontWeight.w600)),
            ),
          );
        }
      }
      children.add(_row(tokens, p, is24, first: first));
      first = false;
    }
    final Widget body;
    if (source.loading) {
      body = const SizedBox.shrink();
    } else if (source.programs.isEmpty) {
      body = Align(
        alignment: Alignment.topLeft,
        child: Padding(
          padding: const EdgeInsets.only(top: 24),
          child: NgStateBlock(icon: 'live', title: t.liveTv.noPrograms, body: ''),
        ),
      );
    } else {
      body = NgSheetList(fadeColor: tokens.base, gap: 4, children: children);
    }
    return ColoredBox(
      color: tokens.base,
      child: Stack(
        children: [
          Positioned(
            left: 64,
            top: 56,
            right: 48,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  source.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NgKit.text(30, 36, tokens.textPrimary, weight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  d.subtitle(n: ngShowScheduleDays),
                  style: NgKit.text(14, 20, tokens.textSecondary, weight: FontWeight.w500),
                ),
              ],
            ),
          ),
          Positioned(left: 64, top: 150, width: 600, bottom: 52, child: body),
          if (source.canRecordShow)
            Positioned(
              right: 48,
              top: 150,
              width: 330,
              child: NgSurfaceBox(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(left: 4, bottom: 8),
                      child: Text(
                        d.seriesTitle,
                        style: NgKit.text(13, 18, tokens.textSecondary, weight: FontWeight.w600),
                      ),
                    ),
                    NgRow(
                      key: const ValueKey('ng-show-record'),
                      label: d.recordNew,
                      focusNode: _panelNode,
                      end: NgRowEnd.toggle(source.seriesRecording),
                      onPressed: () => unawaited(source.toggleSeries(context)),
                    ),
                  ],
                ),
              ),
            ),
          if (widget.showClock) Positioned(right: 48, top: 27, child: _Clock(now: widget.clockNow)),
          Positioned(
            left: 64,
            bottom: 22,
            child: IgnorePointer(
              child: NgKeyHints([('OK', d.hintOk), (t.ng.b7.livetv.holdOk, d.hintHold), (d.keyBack, d.hintBack)]),
            ),
          ),
        ],
      ),
    );
  }
}

class _Clock extends StatelessWidget {
  const _Clock({required this.now});

  final DateTime Function() now;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return SystemClock(
      now: now,
      style: NgKit.text(13, 18, tokens.textPrimary, weight: FontWeight.w600),
    );
  }
}

/// The app's show schedule: the page over Keith's logic. Holds the [LiveTvActionsMixin] he uses to tune and to
/// open the programme sheet, and loads the schedule the way his screen did.
class NgShowSchedule extends StatefulWidget {
  const NgShowSchedule({super.key, required this.showTitle, required this.serverId, required this.channels});

  final String showTitle;
  final String serverId;
  final List<LiveTvChannel> channels;

  @override
  State<NgShowSchedule> createState() => _NgShowScheduleState();
}

class _NgShowScheduleState extends State<NgShowSchedule> with LiveTvActionsMixin<NgShowSchedule> {
  late final AppNgShowScheduleSource _source = AppNgShowScheduleSource(
    host: this,
    multiServer: context.read<MultiServerProvider>(),
    showTitle: widget.showTitle,
    serverId: widget.serverId,
  );

  @override
  List<LiveTvChannel> get liveTvChannels => widget.channels;

  @override
  void dispose() {
    _source.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: NgTokens.of(context).base,
    body: NgShowSchedulePage(source: _source),
  );
}

/// Keith's `LiveTvShowScheduleScreen` data and actions: the EPG for the show from an hour back to 48 hours ahead,
/// his filter (grandparent title, or the title of a movie), recording through `recordProgram` and
/// `confirmDeleteRule`, and his tap.
class AppNgShowScheduleSource extends NgShowScheduleSource {
  AppNgShowScheduleSource({
    required this.host,
    required this.multiServer,
    required this.showTitle,
    required this.serverId,
  });

  final LiveTvActionsMixin<NgShowSchedule> host;
  final MultiServerProvider multiServer;
  final String showTitle;
  final String serverId;

  List<LiveTvProgram> _programs = [];
  bool _loading = true;
  bool _disposed = false;

  @override
  String get title => showTitle;
  @override
  bool get loading => _loading;
  @override
  List<LiveTvProgram> get programs => _programs;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  @override
  Future<void> load() async {
    final client = multiServer.getClientForServer(ServerId(serverId));
    if (client == null) {
      _loading = false;
      notifyListeners();
      return;
    }
    final now = DateTime.now();
    final from = now.subtract(const Duration(hours: 1)).toUtc();
    final to = now.add(const Duration(hours: ngShowScheduleDays * 24)).toUtc();
    final fetched = await client.liveTv.fetchSchedule(from: from, to: to);
    if (_disposed) return;
    _programs = fetched.where((p) {
      if (p.grandparentTitle == showTitle) return true;
      return p.grandparentTitle == null && p.title == showTitle;
    }).toList()..sort((a, b) => (a.beginsAt ?? 0).compareTo(b.beginsAt ?? 0));
    _loading = false;
    notifyListeners();
  }

  @override
  bool get canRecordShow =>
      multiServer.getClientForServer(ServerId(serverId))?.liveTvDvr != null &&
      _programs.any((p) => p.guid != null && p.guid!.isNotEmpty);

  @override
  bool canRecord(LiveTvProgram program) =>
      multiServer.getClientForServer(ServerId(serverId))?.liveTvDvr != null &&
      program.guid != null &&
      program.guid!.isNotEmpty;

  @override
  bool isScheduled(LiveTvProgram program) => program.recordingRuleKey != null;

  @override
  LiveTvChannel? channelFor(LiveTvProgram program) => host.findChannelForProgram(program);

  @override
  Future<void> toggle(BuildContext context, LiveTvProgram program) async {
    final client = multiServer.getClientForServer(ServerId(serverId));
    if (client == null) return;
    if (!context.mounted) return;
    await recordProgram(context, client, program);
    await load();
  }

  @override
  bool get seriesRecording => _programs.any((p) => p.grandparentSubscriptionId?.trim().isNotEmpty ?? false);

  @override
  Future<void> toggleSeries(BuildContext context) async {
    final ruled = _programs.where((p) => p.grandparentSubscriptionId?.trim().isNotEmpty ?? false).firstOrNull;
    if (ruled != null) {
      sheet(context, ruled);
    } else {
      await recordShow(context);
    }
  }

  @override
  Future<void> recordShow(BuildContext context) async {
    final client = multiServer.getClientForServer(ServerId(serverId));
    if (client == null) return;
    // The first showing with a guide id seeds the options sheet (it offers both the episode and the series).
    final seed = _programs.where((p) => p.guid != null && p.guid!.isNotEmpty).firstOrNull;
    if (seed == null) return;
    await recordProgram(context, client, seed);
    await load();
  }

  @override
  void open(BuildContext context, LiveTvProgram program) {
    final channel = channelFor(program);
    if (program.isCurrentlyAiring && channel != null) {
      unawaited(host.tuneChannel(channel));
    } else {
      sheet(context, program);
    }
  }

  @override
  void sheet(BuildContext context, LiveTvProgram program) => unawaited(
    host.showProgramDetails(
      sheetContext: context,
      program: program,
      channel: channelFor(program),
      posterThumb: program.thumb,
      posterServerId: serverId,
    ),
  );
}
