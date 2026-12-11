import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../../../exceptions/media_server_exceptions.dart';
import '../../../i18n/strings.g.dart';
import '../../../iptv/dispatcharr_dvr_client.dart';
import '../../../iptv/iptv_models.dart';
import '../../../iptv/iptv_series_rules.dart';
import '../../../iptv/iptv_source_repository.dart';
import '../../../media/media_server_client.dart';
import '../../../models/media_grab_operation.dart';
import '../../../models/media_subscription.dart';
import '../../../profiles/active_profile_provider.dart';
import '../../../providers/multi_server_provider.dart';
import '../../../screens/livetv/live_tv_server_iteration.dart';
import '../../../screens/livetv/livetv_recording_actions.dart';
import '../../../screens/livetv/recording_extension.dart';
import '../../../screens/sources/source_player_screen.dart';
import '../../../sources/source_models.dart';
import '../../../sources/source_playback.dart';
import '../../../utils/app_logger.dart';
import '../../../utils/apple_store_profile.dart';
import '../../../utils/dialogs.dart';
import '../../../utils/formatters.dart';
import '../../../utils/snackbar_helper.dart';
import '../../core/livetv/ng_recordings_model.dart';
import '../kit/ng_dialogs.dart';

class _ServerRecordings {
  const _ServerRecordings({required this.serverId, required this.client, required this.grabs, required this.rules});

  final String serverId;
  final MediaServerClient client;
  final List<MediaGrabOperation> grabs;
  final List<MediaSubscription> rules;
}

class _Grab {
  const _Grab(this.server, this.op);

  final _ServerRecordings server;
  final MediaGrabOperation op;
}

class _Rule {
  const _Rule(this.server, this.rule);

  final _ServerRecordings server;
  final MediaSubscription rule;
}

typedef _LocalRef = (IptvLocalRecording, IptvLocalRecordingSchedule?);

class _Shelved {
  _Shelved(this.item, this.when, this.show, this.bytes);

  final NgRecItem item;
  final DateTime when;
  final String show;
  final int bytes;
}

/// The Recordings page's data and actions. A PORT of Keith's `RecordingsTab` (liv-03): the same DVR servers, IPTV
/// repository and Dispatcharr calls, the same confirms and the same follow-up reloads, sorted into the four
/// chips. Keith's tab is untouched.
class AppNgRecordingsSource extends NgRecordingsSource {
  AppNgRecordingsSource({
    required this.multiServer,
    required this.profiles,
    required this.repository,
    this.is24Hour = false,
  });

  final MultiServerProvider multiServer;
  final ActiveProfileProvider profiles;
  final IptvSourceRepository repository;

  /// The clock style for the row lines; the page updates it from the media query.
  bool is24Hour;

  List<_ServerRecordings> _servers = [];
  List<IptvLocalRecording> _localRecordings = [];
  List<IptvLocalRecordingSchedule> _localSchedules = [];
  List<IptvSeriesRule> _localSeries = [];
  List<IptvDispatcharrRecording> _dispatcharrRecordings = [];
  List<IptvDispatcharrRule> _dispatcharrRules = [];
  Map<String, String> _transferSources = {};
  String? _iptvError;
  String? _message;
  bool _loading = true;
  int _generation = 0;
  Future<void>? _inFlight;
  bool _again = false;
  bool _disposed = false;
  Map<NgRecChip, List<NgRecItem>> _built = {for (final c in NgRecChip.values) c: const []};

  @override
  bool get loading => _loading;

  @override
  String? get message => _message;

  @override
  String? get notice => _iptvError;

  @override
  List<NgRecItem> items(NgRecChip chip) => _built[chip] ?? const [];

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    super.dispose();
  }

  bool _current(int generation) => !_disposed && generation == _generation;

  // ---- Loading (Keith's _load, _loadOnce) ----

  @override
  Future<void> reload() {
    if (_disposed) return Future.value();
    final inFlight = _inFlight;
    if (inFlight != null) {
      _again = true;
      return inFlight;
    }
    final run = _drain().whenComplete(() => _inFlight = null);
    _inFlight = run;
    return run;
  }

  Future<void> _drain() async {
    do {
      _again = false;
      await _loadOnce();
    } while (!_disposed && _again);
  }

  Future<void> _loadOnce() async {
    final generation = ++_generation;
    _loading =
        _servers.isEmpty &&
        _localRecordings.isEmpty &&
        _localSchedules.isEmpty &&
        _dispatcharrRecordings.isEmpty &&
        _dispatcharrRules.isEmpty;
    notifyListeners();

    final results = <_ServerRecordings>[];
    var anyAdminError = false;
    var anyOtherError = false;
    await forEachLiveTvServer(
      multiServer,
      resolveClient: multiServer.getClientForServer,
      isCurrent: () => _current(generation),
      body: (client, serverInfo) async {
        final dvr = client.liveTvDvr;
        if (dvr == null) return;
        final grabs = await dvr.fetchScheduledRecordings();
        if (!_current(generation)) return;
        final rules = await dvr.fetchRecordingRules();
        if (!_current(generation)) return;
        results.add(_ServerRecordings(serverId: serverInfo.serverId, client: client, grabs: grabs, rules: rules));
      },
      onError: (client, serverInfo, error, stackTrace) {
        if (!_current(generation)) return;
        appLogger.e('Failed to load recordings for ${serverInfo.serverId}', error: error);
        if (error is MediaServerHttpException && error.statusCode == 403) {
          anyAdminError = true;
        } else {
          anyOtherError = true;
        }
      },
    );
    if (!_current(generation)) return;

    final profileId = profiles.activeId;
    var localRecordings = <IptvLocalRecording>[];
    var localSchedules = <IptvLocalRecordingSchedule>[];
    var localSeries = <IptvSeriesRule>[];
    final transfers = <String, String>{};
    var dispatcharrRecordings = <IptvDispatcharrRecording>[];
    var dispatcharrRules = <IptvDispatcharrRule>[];
    var iptvFailed = false;
    if (profileId != null && !appleStoreRestricted) {
      try {
        localRecordings = await repository.localRecordings(profileId);
        localSchedules = await repository.localRecordingSchedules(profileId: profileId);
        localSeries = await repository.seriesRules.list(profileId);
        for (final source in await repository.sources(profileId)) {
          if (localSchedules.isNotEmpty && await repository.supportsDispatcharrDvr(profileId, source.id)) {
            transfers[source.id] = source.displayName;
          }
        }
      } on Object catch (error, stackTrace) {
        iptvFailed = true;
        appLogger.e('Failed to load local IPTV recordings', error: error, stackTrace: stackTrace);
      }
      try {
        dispatcharrRecordings = await repository.dispatcharrRecordings(profileId);
        dispatcharrRules = await repository.dispatcharrRules(profileId);
      } on Object catch (error, stackTrace) {
        iptvFailed = true;
        appLogger.e('Failed to load Dispatcharr DVR items', error: error, stackTrace: stackTrace);
      }
    }
    if (!_current(generation)) return;

    _servers = results;
    _localRecordings = localRecordings;
    _localSchedules = localSchedules;
    _localSeries = localSeries;
    _transferSources = transfers;
    _dispatcharrRecordings = dispatcharrRecordings;
    _dispatcharrRules = dispatcharrRules;
    _iptvError = iptvFailed ? t.iptv.recordingLoadFailed : null;
    _loading = false;
    final hasIptvItems =
        localRecordings.isNotEmpty ||
        localSchedules.isNotEmpty ||
        localSeries.isNotEmpty ||
        dispatcharrRecordings.isNotEmpty ||
        dispatcharrRules.isNotEmpty;
    final nothing = results.isEmpty && !hasIptvItems;
    _message = nothing && anyAdminError
        ? t.liveTv.dvrAdminRequired
        : (nothing && anyOtherError && _iptvError == null ? t.liveTv.recordingFailed : null);
    _rebuild();
    notifyListeners();
  }

  // ---- Sorting into chips ----

  void _rebuild() {
    final recorded = <NgRecItem>[];
    final coming = <NgRecItem>[];
    final series = <NgRecItem>[];
    final problems = <NgRecItem>[];

    final activeByRecording = {
      for (final s in _localSchedules)
        if (s.state == 'recording' && s.recordingId != null) s.recordingId!: s,
    };
    final recordingIds = {for (final r in _localRecordings) r.id};

    // Recordings made on this device and on Dispatcharr (sorted below, then folded by show).
    final shelf = <_Shelved>[];
    for (final r in _localRecordings) {
      final item = _localRecordingItem(r, activeByRecording[r.id]);
      if (item.problem) {
        problems.add(item);
      } else {
        shelf.add(_Shelved(item, r.startedAt.toLocal(), item.title, r.sizeBytes ?? 0));
      }
    }
    for (final r in _dispatcharrRecordings) {
      shelf.add(
        _Shelved(
          _dispatcharrRecordingItem(r),
          r.startedAt?.toLocal() ?? DateTime.fromMillisecondsSinceEpoch(0),
          r.title,
          0,
        ),
      );
    }
    recorded.addAll(_group(shelf));

    // Server grabs: recording now goes with the recordings, the rest is coming up, errors are problems.
    final grabs = <_Grab>[
      for (final server in _servers)
        for (final op in server.grabs) _Grab(server, op),
    ]..sort((a, b) => (a.op.program?.beginsAt ?? 0).compareTo(b.op.program?.beginsAt ?? 0));
    for (final grab in grabs) {
      final item = _grabItem(grab);
      final status = grab.op.status ?? 'scheduled';
      if (status == 'error') {
        problems.add(item);
      } else if (status == 'grabbing') {
        recorded.insert(0, item);
      } else {
        coming.add(item);
      }
    }

    for (final s in _localSchedules) {
      final item = _scheduleItem(s);
      if (s.state == 'failed' || s.state == 'missed') {
        problems.add(item);
      } else if (s.state == 'recording' && s.recordingId != null && recordingIds.contains(s.recordingId)) {
        // The matching recording row carries Extend.
      } else {
        coming.add(item);
      }
    }

    for (final rule in _localSeries) {
      series.add(_seriesItem(rule));
    }
    final rules =
        <_Rule>[
          for (final server in _servers)
            for (final rule in server.rules) _Rule(server, rule),
        ]..sort((a, b) {
          final byType = (a.rule.type ?? 0).compareTo(b.rule.type ?? 0);
          return byType != 0 ? byType : (a.rule.title ?? '').compareTo(b.rule.title ?? '');
        });
    for (final r in rules) {
      series.add(_ruleItem(r));
    }
    for (final r in _dispatcharrRules) {
      series.add(_dispatcharrRuleItem(r));
    }

    _built = {
      NgRecChip.recorded: recorded,
      NgRecChip.comingUp: coming,
      NgRecChip.series: series,
      NgRecChip.problems: problems,
    };
  }

  /// Recording now first, then newest first; two or more recordings of one show fold into a group row.
  List<NgRecItem> _group(List<_Shelved> shelf) {
    shelf.sort((a, b) {
      if (a.item.recordingNow != b.item.recordingNow) return a.item.recordingNow ? -1 : 1;
      return b.when.compareTo(a.when);
    });
    final byShow = <String, List<_Shelved>>{};
    for (final s in shelf) {
      if (!s.item.recordingNow) byShow.putIfAbsent(s.show.toLowerCase(), () => []).add(s);
    }
    final out = <NgRecItem>[];
    final emitted = <String>{};
    for (final s in shelf) {
      final key = s.show.toLowerCase();
      final members = byShow[key];
      if (s.item.recordingNow || members == null || members.length < 2) {
        out.add(s.item);
        continue;
      }
      if (!emitted.add(key)) continue;
      var total = 0;
      for (final m in members) {
        total += m.bytes;
      }
      out.add(
        NgRecItem(
          id: 'group:$key',
          kind: NgRecKind.group,
          chip: NgRecChip.recorded,
          title: s.show,
          meta:
              '${t.ng.s3c.recordings.episodes(n: members.length)} · ${t.ng.s3c.recordings.newest(day: formatRelativeDayLabel(members.first.when))}',
          size: total > 0 ? ByteFormatter.formatBytes(total) : null,
          ref: null,
          artPath: members.first.item.artPath,
          artServerId: members.first.item.artServerId,
          children: [for (final m in members) m.item],
        ),
      );
    }
    return out;
  }

  // ---- Rows ----

  NgRecItem _localRecordingItem(IptvLocalRecording r, IptvLocalRecordingSchedule? active) {
    final isRecording = r.isRecording;
    final failed = r.state != 'complete' && !isRecording;
    final canPlay = r.state == 'complete' || (failed && (r.sizeBytes ?? 0) > 0);
    final started = r.startedAt.toLocal();
    final meta = <String>[
      if (isRecording)
        if (active != null)
          t.viewing.recordsUntil(time: _clock(active.endsAt.toLocal()))
        else
          t.liveTv.recordingInProgress
      else ...[
        formatRelativeDayLabel(started),
        if (r.durationSeconds case final s? when s > 0) formatDurationTextual(s * 1000),
      ],
      if (failed) t.iptv.recordingInterrupted,
    ];
    final extend = isRecording && active != null;
    final ref = (r, active);
    return NgRecItem(
      id: 'rec:${r.id}',
      kind: NgRecKind.localRecording,
      chip: failed ? NgRecChip.problems : NgRecChip.recorded,
      title: r.programmeTitle?.isNotEmpty == true ? r.programmeTitle! : r.title,
      meta: meta.join(' · '),
      size: (r.sizeBytes ?? 0) > 0 ? ByteFormatter.formatBytes(r.sizeBytes!) : null,
      recordingNow: isRecording,
      problem: failed,
      ref: ref,
      actions: [if (canPlay) NgRecAction.play, if (extend) NgRecAction.extend, if (!isRecording) NgRecAction.delete],
      primary: extend ? NgRecAction.extend : (canPlay ? NgRecAction.play : null),
    );
  }

  NgRecItem _dispatcharrRecordingItem(IptvDispatcharrRecording r) {
    final when = r.startedAt?.toLocal();
    return NgRecItem(
      id: 'dis:${r.sourceId}:${r.id}',
      kind: NgRecKind.dispatcharrRecording,
      chip: NgRecChip.recorded,
      title: r.title,
      meta: [
        if (when != null) formatRelativeDayLabel(when),
        ?r.channelName,
        r.sourceName,
        if (!r.isComplete && !r.isRecording) r.state,
      ].join(' · '),
      recordingNow: r.isRecording,
      ref: r,
      actions: [if (r.isComplete) NgRecAction.play, if (r.isRecording) NgRecAction.stop, NgRecAction.delete],
      primary: r.isComplete ? NgRecAction.play : null,
    );
  }

  NgRecItem _scheduleItem(IptvLocalRecordingSchedule s) {
    final starts = s.startsAt.toLocal();
    final ends = s.endsAt.toLocal();
    final active = s.state == 'recording' || s.state == 'starting';
    final failed = s.state == 'failed';
    final missed = s.state == 'missed';
    final transferable =
        _transferSources.isNotEmpty &&
        (s.state == 'transfer_pending' || s.state == 'scheduled' && s.startsAt.isAfter(DateTime.now()));
    final stateLabel = s.state == 'transfer_pending'
        ? '${t.iptv.dispatcharr} · ${t.explore.badge.requested}'
        : failed
        ? _failure(s.errorCode)
        : missed
        ? t.iptv.recordingMissed
        : null;
    return NgRecItem(
      id: 'sch:${s.id}',
      kind: NgRecKind.localSchedule,
      chip: failed || missed ? NgRecChip.problems : NgRecChip.comingUp,
      title: s.programmeTitle?.isNotEmpty == true ? s.programmeTitle! : s.title,
      meta: [
        formatRelativeDayLabel(starts),
        _clock(starts),
        formatDurationTextual(ends.difference(starts).inMilliseconds),
        ?stateLabel,
        if (active) t.viewing.recordsUntil(time: _clock(ends)),
      ].join(' · '),
      recordingNow: s.state == 'recording',
      problem: failed || missed,
      ref: s,
      actions: [
        if (transferable) NgRecAction.transfer,
        if (s.state == 'recording') NgRecAction.extend,
        if (s.state == 'scheduled') NgRecAction.cancel,
      ],
      primary: s.state == 'recording'
          ? NgRecAction.extend
          : s.state == 'scheduled'
          ? NgRecAction.cancel
          : null,
    );
  }

  NgRecItem _grabItem(_Grab grab) {
    final program = grab.op.program;
    final status = grab.op.status ?? 'scheduled';
    final start = program?.startTime;
    final end = program?.endTime;
    final time = start == null
        ? ''
        : [
            formatRelativeDayLabel(start),
            _clock(start),
            if (end != null) formatDurationTextual(end.difference(start).inMilliseconds),
          ].join(' · ');
    return NgRecItem(
      id: 'grab:${grab.server.serverId}:${grab.op.operationKey}',
      kind: NgRecKind.serverGrab,
      chip: NgRecChip.comingUp,
      title: program?.displayTitle ?? grab.op.key ?? '',
      meta: [
        if (time.isNotEmpty) time,
        if (program?.channelCallSign case final call? when call.isNotEmpty) call,
        if (status == 'error') t.common.error,
      ].join(' · '),
      recordingNow: status == 'grabbing',
      problem: status == 'error',
      ref: grab,
      artPath: program?.thumb,
      artServerId: grab.server.serverId,
      actions: const [NgRecAction.cancel],
      primary: NgRecAction.cancel,
    );
  }

  NgRecItem _seriesItem(IptvSeriesRule rule) => NgRecItem(
    id: 'ser:${rule.id}',
    kind: NgRecKind.localSeries,
    chip: NgRecChip.series,
    title: rule.title,
    meta: rule.channelName,
    ref: rule,
    glyph: 'refresh',
    actions: const [NgRecAction.removeSeries],
    primary: NgRecAction.removeSeries,
  );

  NgRecItem _ruleItem(_Rule entry) {
    final rule = entry.rule;
    final isSeries = rule.type == 2;
    return NgRecItem(
      id: 'rule:${entry.server.serverId}:${rule.key}',
      kind: NgRecKind.serverRule,
      chip: NgRecChip.series,
      title: rule.title ?? '',
      meta: [
        if (isSeries) t.liveTv.recordSeries else t.liveTv.recordEpisode,
        if (rule.airingsType != null && rule.airingsType!.isNotEmpty) rule.airingsType!,
        if (rule.grabOperations.isNotEmpty) t.liveTv.recordingsCount(count: rule.grabOperations.length.toString()),
      ].join(' · '),
      ref: entry,
      glyph: 'refresh',
      actions: const [NgRecAction.editRule, NgRecAction.deleteRule],
    );
  }

  NgRecItem _dispatcharrRuleItem(IptvDispatcharrRule rule) => NgRecItem(
    id: 'drule:${rule.sourceId}:${rule.id}',
    kind: NgRecKind.dispatcharrRule,
    chip: NgRecChip.series,
    title: rule.title,
    meta: rule.kind,
    ref: rule,
    glyph: 'refresh',
    actions: const [NgRecAction.deleteRule],
    primary: NgRecAction.deleteRule,
  );

  String _clock(DateTime time) => formatClockTime(time, is24Hour: is24Hour);

  String _failure(String? code) => switch (code) {
    'app_interrupted' => t.iptv.recordingAppClosed,
    'storage_low' => t.iptv.recordingStorageLow,
    'recording_encrypted_hls' => t.iptv.recordingEncryptedHls,
    'authentication' => t.iptv.recordingProviderAuthentication,
    'permission' => t.iptv.recordingProviderPermission,
    _ => t.iptv.recordingInterrupted,
  };

  @override
  String label(NgRecItem item, NgRecAction action) => switch (action) {
    NgRecAction.play => t.iptv.play,
    NgRecAction.extend => t.viewing.extendRecording,
    NgRecAction.stop => t.iptv.stopRecording,
    NgRecAction.delete => t.common.delete,
    NgRecAction.cancel => item.kind == NgRecKind.serverGrab ? t.liveTv.cancelRecording : t.iptv.cancelSchedule,
    NgRecAction.transfer =>
      item.ref is IptvLocalRecordingSchedule && (item.ref! as IptvLocalRecordingSchedule).state == 'transfer_pending'
          ? t.common.retry
          : '${t.iptv.dispatcharr} · ${t.iptv.scheduleRecording}',
    NgRecAction.editRule => t.liveTv.editRuleAction,
    NgRecAction.deleteRule => t.common.delete,
    NgRecAction.removeSeries => t.common.delete,
  };

  // ---- Actions (Keith's, one for one) ----

  @override
  Future<void> run(BuildContext context, NgRecItem item, NgRecAction action) async {
    switch ((item.kind, action)) {
      case (NgRecKind.localRecording, NgRecAction.play):
        await _playLocal(context, (item.ref! as _LocalRef).$1);
      case (NgRecKind.localRecording, NgRecAction.extend):
        final active = (item.ref! as _LocalRef).$2;
        if (active != null) await _extend(context, active);
      case (NgRecKind.localRecording, NgRecAction.delete):
        await _deleteLocal(context, (item.ref! as _LocalRef).$1);
      case (NgRecKind.dispatcharrRecording, _):
        await _dispatcharr(context, item.ref! as IptvDispatcharrRecording, action);
      case (NgRecKind.localSchedule, NgRecAction.extend):
        await _extend(context, item.ref! as IptvLocalRecordingSchedule);
      case (NgRecKind.localSchedule, NgRecAction.cancel):
        await _cancelSchedule(context, item.ref! as IptvLocalRecordingSchedule);
      case (NgRecKind.localSchedule, NgRecAction.transfer):
        await _transfer(context, item.ref! as IptvLocalRecordingSchedule);
      case (NgRecKind.serverGrab, NgRecAction.cancel):
        final grab = item.ref! as _Grab;
        if (await confirmCancelGrab(context, grab.server.client, grab.op)) await reload();
      case (NgRecKind.serverRule, NgRecAction.editRule):
        final entry = item.ref! as _Rule;
        final outcome = await editRecordingRule(context, entry.server.client, entry.rule);
        if (outcome == RecordOutcome.updated) await reload();
      case (NgRecKind.serverRule, NgRecAction.deleteRule):
        final entry = item.ref! as _Rule;
        if (await confirmDeleteRule(context, entry.server.client, entry.rule)) await reload();
      case (NgRecKind.localSeries, NgRecAction.removeSeries):
        await _removeSeries(context, item.ref! as IptvSeriesRule);
      case (NgRecKind.dispatcharrRule, NgRecAction.deleteRule):
        await _deleteDispatcharrRule(context, item.ref! as IptvDispatcharrRule);
      default:
        break;
    }
  }

  Future<void> _extend(BuildContext context, IptvLocalRecordingSchedule schedule) async {
    await extendIptvRecording(context, schedule);
    await reload();
  }

  Future<void> _playLocal(BuildContext context, IptvLocalRecording recording) async {
    final file = File(recording.filePath);
    if (!await file.exists()) {
      if (context.mounted) showErrorSnackBar(context, t.iptv.recordingFileMissing);
      return;
    }
    final fileId = 'iptv-recording:${recording.id}';
    final extension = p.extension(recording.filePath).toLowerCase();
    final mediaFile = PublicationFile(
      id: fileId,
      name: p.basename(recording.filePath),
      mimeType: switch (extension) {
        '.mkv' => 'video/x-matroska',
        '.m3u8' => 'application/vnd.apple.mpegurl',
        '.mp4' => 'video/mp4',
        _ => 'video/mp2t',
      },
      size: await file.length(),
    );
    final entry = SourceEntry(
      sourceId: 'iptv-recordings:${recording.profileId}',
      id: recording.id,
      title: recording.programmeTitle?.isNotEmpty == true ? recording.programmeTitle! : recording.title,
      description: '${recording.title}\n${recording.startedAt.toLocal()}',
      kind: SourceItemKind.video,
      files: [mediaFile],
    );
    if (!context.mounted || profiles.activeId != recording.profileId) return;
    await context.read<SourcePlayback>().start(
      entry,
      [mediaFile],
      playbackMode: PublicationMode.watching,
      localOverrides: {fileId: file.uri},
      persistProgress: false,
    );
    if (!context.mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SourcePlayerScreen()));
  }

  Future<void> _deleteLocal(BuildContext context, IptvLocalRecording recording) async {
    final confirmed = await showConfirmDialog(
      context,
      title: t.iptv.deleteRecording,
      message: t.iptv.deleteRecordingConfirm,
      confirmText: t.common.delete,
      isDestructive: true,
    );
    if (!confirmed || !context.mounted) return;
    try {
      await repository.deleteLocalRecording(recording.profileId, recording.id);
      if (!context.mounted) return;
      showSnackBar(context, t.iptv.recordingDeleted);
      await reload();
    } on Object {
      if (context.mounted) showErrorSnackBar(context, t.iptv.recordingActionFailed);
    }
  }

  Future<void> _transfer(BuildContext context, IptvLocalRecordingSchedule schedule) async {
    if (profiles.activeId != schedule.profileId) return;
    try {
      String? destination;
      if (schedule.state != 'transfer_pending') {
        destination = await showNgChoiceDialog<String>(
          context,
          title: '${t.iptv.dispatcharr} · ${t.iptv.scheduleRecording}',
          options: [for (final target in _transferSources.entries) (target.key, target.value)],
        );
        if (destination == null || !context.mounted || profiles.activeId != schedule.profileId) return;
      }
      await repository.transferLocalRecording(schedule, targetSourceId: destination);
      if (context.mounted) showSnackBar(context, t.iptv.dispatcharrRecordings);
    } on Object {
      if (context.mounted) showErrorSnackBar(context, t.iptv.recordingActionFailed);
    } finally {
      await reload();
    }
  }

  Future<void> _removeSeries(BuildContext context, IptvSeriesRule rule) async {
    final approved = await showConfirmDialog(
      context,
      title: t.common.delete,
      message: '${rule.title} · ${rule.channelName}',
      confirmText: t.common.delete,
      isDestructive: true,
    );
    if (!context.mounted || !approved || profiles.activeId != rule.profileId) return;
    try {
      await repository.seriesRules.remove(rule.profileId, rule.id);
      await reload();
    } catch (_) {
      if (context.mounted) showErrorSnackBar(context, t.iptv.recordingActionFailed); // Keep the existing rule.
    }
  }

  Future<void> _cancelSchedule(BuildContext context, IptvLocalRecordingSchedule schedule) async {
    final profileId = profiles.activeId;
    if (profileId == null || schedule.state != 'scheduled') return;
    final confirmed = await showConfirmDialog(
      context,
      title: t.iptv.cancelLocalRecording,
      message: t.iptv.cancelLocalRecordingConfirm(programme: schedule.programmeTitle ?? schedule.title),
      confirmText: t.iptv.cancelSchedule,
      isDestructive: true,
    );
    if (!confirmed || !context.mounted) return;
    try {
      await repository.cancelLocalRecordingSchedule(profileId, schedule.id);
      if (context.mounted) {
        showSnackBar(context, t.iptv.localRecordingCancelled);
        await reload();
      }
    } on Object {
      if (context.mounted) showErrorSnackBar(context, t.iptv.recordingActionFailed);
    }
  }

  Future<void> _dispatcharr(BuildContext context, IptvDispatcharrRecording recording, NgRecAction action) async {
    final profileId = profiles.activeId;
    if (profileId == null) return;
    if (action == NgRecAction.play) {
      await _playDispatcharr(context, profileId, recording);
      return;
    }
    if (action == NgRecAction.delete) {
      final confirmed = await showConfirmDialog(
        context,
        title: t.iptv.deleteRecording,
        message: t.iptv.deleteDispatcharrRecordingConfirm,
        confirmText: t.common.delete,
        isDestructive: true,
      );
      if (!confirmed || !context.mounted) return;
    }
    try {
      if (action == NgRecAction.stop) {
        await repository.stopDispatcharrRecording(profileId, recording);
      } else {
        await repository.deleteDispatcharrRecording(profileId, recording);
      }
      if (!context.mounted) return;
      showSnackBar(context, action == NgRecAction.stop ? t.iptv.recordingStopped : t.iptv.recordingDeleted);
      await reload();
    } on Object {
      if (context.mounted) showErrorSnackBar(context, t.iptv.recordingActionFailed);
    }
  }

  Future<void> _playDispatcharr(BuildContext context, String profileId, IptvDispatcharrRecording recording) async {
    try {
      final playback = await repository.dispatcharrRecordingPlayback(profileId, recording);
      if (!context.mounted) return;
      final extension = p.extension(recording.filePath ?? '').toLowerCase();
      final mediaExtension = extension.isEmpty ? '.ts' : extension;
      final fileId = 'dispatcharr-recording:${recording.sourceId}:${recording.id}';
      final file = PublicationFile(
        id: fileId,
        name: '${recording.title}$mediaExtension',
        mimeType: mediaExtension == '.mkv' ? 'video/x-matroska' : 'video/mp2t',
        streamOnly: true,
      );
      final entry = SourceEntry(
        sourceId: 'dispatcharr-recordings:${recording.sourceId}',
        id: recording.id,
        title: recording.title,
        description: [recording.channelName, recording.startedAt?.toLocal().toString()].whereType<String>().join('\n'),
        kind: SourceItemKind.video,
        files: [file],
      );
      await context.read<SourcePlayback>().start(
        entry,
        [file],
        playbackMode: PublicationMode.watching,
        localOverrides: {fileId: playback.uri},
        localOverrideHeaders: {fileId: playback.headers},
        persistProgress: false,
      );
      if (!context.mounted) return;
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SourcePlayerScreen()));
    } on Object {
      if (context.mounted) showErrorSnackBar(context, t.iptv.recordingActionFailed);
    }
  }

  Future<void> _deleteDispatcharrRule(BuildContext context, IptvDispatcharrRule rule) async {
    final confirmed = await showConfirmDialog(
      context,
      title: t.iptv.deleteRecordingRule,
      message: t.iptv.deleteRecordingRuleConfirm,
      confirmText: t.common.delete,
      isDestructive: true,
    );
    if (!confirmed || !context.mounted) return;
    final profileId = profiles.activeId;
    if (profileId == null) return;
    try {
      await repository.deleteDispatcharrRule(profileId, rule);
      if (!context.mounted) return;
      showSnackBar(context, t.iptv.recordingDeleted);
      await reload();
    } on Object {
      if (context.mounted) showErrorSnackBar(context, t.iptv.recordingActionFailed);
    }
  }
}
