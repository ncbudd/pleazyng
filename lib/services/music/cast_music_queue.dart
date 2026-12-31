import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_chrome_cast/flutter_chrome_cast.dart';

import '../../media/ids.dart';
import '../../media/media_item.dart';
import '../../media/media_server_client.dart';
import '../cast_playback_ownership.dart';
import '../multi_server_manager.dart';
import 'cast_music_output.dart';
import 'music_device_session.dart';
import 'music_playback_service.dart';
import 'music_queue_controller.dart';
import 'music_transfer_snapshot.dart';
import 'music_account_scope.dart';

class CastMusicQueue {
  CastMusicQueue._(this.items, this._snapshot, this.token, this.authorized, this._accounts);

  static const maxTracks = 4096;
  static const maxChunkTracks = 32;
  static const maxRequestBytes = 48 * 1024;
  static const maxRecoveryBytes = 4 * 1024 * 1024;
  static const resolveConcurrency = 4;
  static const resolveTimeout = Duration(minutes: 5);
  static const ownerKey = 'pleazyngOwner';
  static const occurrenceKey = 'pleazyngOccurrence';

  final List<GoogleCastQueueItem> items;
  final MusicTransferSnapshot _snapshot;
  final String token;
  final bool Function() authorized;
  final Map<String, String> _accounts;
  int? _mediaSessionId;

  int get cursor => _snapshot.queue.cursor;

  List<({int start, List<GoogleCastQueueItem> items})> _batches(Duration position) {
    final result = <({int start, List<GoogleCastQueueItem> items})>[];
    var start = 0;
    var current = <GoogleCastQueueItem>[];
    for (var index = 0; index < items.length; index++) {
      final candidate = [...current, items[index]];
      final loadBytes = utf8
          .encode(
            jsonEncode({
              'queueItems': [
                for (final item in candidate) {...item.toMap(), 'autoPlay': item.autoPlay},
              ],
              'options': GoogleCastQueueLoadOptions(startIndex: 0, playPosition: position).toMap(android: true),
            }),
          )
          .length;
      if (current.isNotEmpty && (candidate.length > maxChunkTracks || loadBytes > maxRequestBytes)) {
        result.add((start: start, items: List.unmodifiable(current)));
        start = index;
        current = [items[index]];
      } else {
        current = candidate;
      }
      if (current.length == 1) {
        final singleBytes = utf8
            .encode(
              jsonEncode({
                'queueItems': [
                  {...current.single.toMap(), 'autoPlay': current.single.autoPlay},
                ],
                'options': GoogleCastQueueLoadOptions(startIndex: 0, playPosition: position).toMap(android: true),
              }),
            )
            .length;
        if (singleBytes > maxRequestBytes) throw StateError('A Cast item exceeds the message budget');
      }
    }
    if (current.isNotEmpty) result.add((start: start, items: List.unmodifiable(current)));
    return List.unmodifiable(result);
  }

  Map<String, dynamic> recoveryDocument(CastReceiverKey connection, {DateTime? now}) {
    if (_mediaSessionId == null || !authorized()) throw StateError('Cast queue is not acknowledged');
    final document = {
      'version': 1,
      'token': token,
      'session': connection.session,
      'device': connection.device,
      'mediaSession': _mediaSessionId,
      'created': (now ?? DateTime.now()).millisecondsSinceEpoch,
      'accounts': _accounts,
      'snapshot': _snapshot.toJson(itemLimit: maxTracks),
    };
    if (utf8.encode(jsonEncode(document)).length > maxRecoveryBytes) {
      throw StateError('Cast recovery queue exceeds the local storage budget');
    }
    return document;
  }

  /// Recovers control only. No streams are resolved or loaded into the receiver.
  static CastMusicQueue? recover(
    Map<String, dynamic> document, {
    required MultiServerManager manager,
    required CastReceiverKey connection,
    required GoggleCastMediaStatus? status,
    DateTime? now,
  }) {
    try {
      if (utf8.encode(jsonEncode(document)).length > maxRecoveryBytes) return null;
      final token = document['token'], mediaSession = document['mediaSession'], created = document['created'];
      final clock = (now ?? DateTime.now()).millisecondsSinceEpoch;
      if (document['version'] != 1 ||
          token is! String ||
          token.isEmpty ||
          token.length > 128 ||
          document['session'] != connection.session ||
          document['device'] != connection.device ||
          mediaSession is! int ||
          mediaSession <= 0 ||
          created is! int ||
          created > clock ||
          clock - created > const Duration(days: 7).inMilliseconds) {
        return null;
      }
      final snapshot = MusicTransferSnapshot.tryParse(document['snapshot'], itemLimit: maxTracks);
      if (snapshot == null || snapshot.queue.items.length > maxTracks || snapshot.queue.order.length > maxTracks) {
        return null;
      }
      final accounts = Map<String, String>.from(document['accounts'] as Map);
      final sources = <ServerId, ({MediaServerClient client, Object? authentication})>{};
      for (final track in snapshot.queue.items) {
        final id = ServerId(track.serverId!);
        final client = manager.getClient(id);
        if (client == null ||
            client.backend != track.backend ||
            client.isOfflineMode ||
            !manager.isServerVisible(id) ||
            accounts[id.value] != musicAccountScope(client)) {
          return null;
        }
        sources[id] = (client: client, authentication: client.authenticationSessionId);
      }
      if (sources.length != accounts.length) return null;
      bool authorized() => sources.entries.every(
        (source) =>
            identical(manager.getClient(source.key), source.value.client) &&
            identical(source.value.client.authenticationSessionId, source.value.authentication) &&
            accounts[source.key.value] == musicAccountScope(source.value.client) &&
            !source.value.client.isOfflineMode &&
            manager.isServerVisible(source.key),
      );
      final queue = CastMusicQueue._(
        List.unmodifiable([
          for (var index = 0; index < snapshot.queue.items.length; index++)
            GoogleCastQueueItem(
              mediaInformation: GoogleCastMediaInformation(
                contentId: 'pleazyng:$token:$index',
                contentType: 'audio/*',
                streamType: CastMediaStreamType.buffered,
                customData: {ownerKey: token, occurrenceKey: index.toString()},
              ),
            ),
        ]),
        snapshot,
        token,
        authorized,
        accounts,
      ).._mediaSessionId = mediaSession;
      return queue.matchesMedia(status) ? queue : null;
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    } on ArgumentError {
      return null;
    }
  }

  GoogleCastMediaRepeatMode get _repeat => switch (_snapshot.queue.repeatMode) {
    MusicRepeatMode.off => GoogleCastMediaRepeatMode.off,
    MusicRepeatMode.one => GoogleCastMediaRepeatMode.single,
    MusicRepeatMode.all => GoogleCastMediaRepeatMode.all,
  };

  static MusicRepeatMode? _localRepeat(GoggleCastMediaStatus? status) => switch (status?.repeatMode) {
    GoogleCastMediaRepeatMode.off => MusicRepeatMode.off,
    GoogleCastMediaRepeatMode.single => MusicRepeatMode.one,
    GoogleCastMediaRepeatMode.all => MusicRepeatMode.all,
    _ => null,
  };

  GoogleCastQueueLoadOptions options(Duration position, {int? startIndex}) =>
      GoogleCastQueueLoadOptions(startIndex: startIndex ?? cursor, playPosition: position, repeatMode: _repeat);

  bool _matchesQueueItems(List<GoogleCastQueueItem> received, List<int> occurrences) {
    if (received.length != occurrences.length) return false;
    final ids = <int>{};
    for (final (index, item) in received.indexed) {
      final occurrence = occurrences[index];
      final media = item.mediaInformation;
      final itemId = item.itemId;
      if (itemId == null ||
          itemId <= 0 ||
          !ids.add(itemId) ||
          media.contentId != items[occurrence].mediaInformation.contentId ||
          media.customData?[ownerKey] != token ||
          media.customData?[occurrenceKey] != occurrence.toString()) {
        return false;
      }
    }
    return true;
  }

  Future<void> _waitForQueueItems({
    required List<int> occurrences,
    required List<GoogleCastQueueItem> Function() receiverItems,
    required Stream<List<GoogleCastQueueItem>> queueItems,
    required Stream<void> invalidated,
    required bool Function() current,
  }) async {
    bool matches(List<GoogleCastQueueItem> value) => current() && _matchesQueueItems(value, occurrences);
    final acknowledged = Completer<void>();
    final queueSubscription = queueItems.listen(
      (value) {
        if (acknowledged.isCompleted) return;
        try {
          if (matches(value)) acknowledged.complete();
        } catch (error, stack) {
          acknowledged.completeError(error, stack);
        }
      },
      onError: (Object error, StackTrace stack) {
        if (!acknowledged.isCompleted) acknowledged.completeError(error, stack);
      },
      onDone: () {
        if (!acknowledged.isCompleted) acknowledged.completeError(StateError('Cast queue stream closed'));
      },
    );
    final invalidationSubscription = invalidated.listen((_) {
      if (!acknowledged.isCompleted) acknowledged.completeError(StateError('Cast queue was invalidated'));
    });
    final deadline = Timer(const Duration(seconds: 15), () {
      if (!acknowledged.isCompleted) {
        acknowledged.completeError(TimeoutException('Cast queue update was not acknowledged'));
      }
    });
    try {
      if (matches(receiverItems()) && !acknowledged.isCompleted) acknowledged.complete();
      await acknowledged.future;
    } finally {
      deadline.cancel();
      await queueSubscription.cancel();
      await invalidationSubscription.cancel();
    }
    if (!matches(receiverItems())) throw StateError('Cast did not acknowledge the complete queue chunk');
  }

  /// The native SDK clones only the acknowledged current queue item. No media
  /// URLs cross this channel and the receiver must remain paused throughout.
  Future<bool> armRepeat(CastReceiverKey connection, GoggleCastMediaStatus status) async {
    if (_repeat == GoogleCastMediaRepeatMode.off ||
        !authorized() ||
        !acknowledges(status, CastMediaPlayerState.paused)) {
      return false;
    }
    return await const MethodChannel('com.pleazyng/cast_music_queue')
            .invokeMethod<bool>('armRepeat', {
              'session': connection.session,
              'device': connection.device,
              'mediaSession': status.mediaSessionID,
              'item': status.currentItemId,
              'token': token,
              'occurrence': cursor.toString(),
              'contentId': items[cursor].mediaInformation.contentId,
              'repeat': _repeat.value,
            })
            .timeout(const Duration(seconds: 10)) ==
        true;
  }

  bool matches(CastReceiverKey connection, CastReceiverKey? current, GoggleCastMediaStatus? status) =>
      connection == current && matchesMedia(status);

  bool matchesMedia(GoggleCastMediaStatus? status) => _occurrence(status) != null;

  int? _occurrence(GoggleCastMediaStatus? status) {
    final custom = status?.mediaInformation?.customData;
    final rawIndex = custom?[occurrenceKey];
    final index = rawIndex is String ? int.tryParse(rawIndex) : null;
    if (status == null ||
        status.mediaSessionID <= 0 ||
        (_mediaSessionId != null && _mediaSessionId != status.mediaSessionID) ||
        (status.currentItemId ?? 0) <= 0 ||
        custom?[ownerKey] != token ||
        index == null ||
        index < 0 ||
        index >= items.length ||
        status.mediaInformation?.contentId != items[index].mediaInformation.contentId) {
      return null;
    }
    return index;
  }

  bool acknowledges(GoggleCastMediaStatus? status, CastMediaPlayerState state) =>
      _occurrence(status) == cursor && status?.playerState == state && status?.repeatMode == _repeat;

  bool isFinalOccurrence(GoggleCastMediaStatus? status) =>
      status?.repeatMode == GoogleCastMediaRepeatMode.off && _occurrence(status) == items.length - 1;

  /// Return requires the full original occurrence order, not just a matching
  /// current track. Sparse caches and receiver edits cannot restore stale order.
  bool canReturn(GoggleCastMediaStatus? status, List<GoogleCastQueueItem> received) {
    final current = _occurrence(status);
    if (!authorized() ||
        _mediaSessionId == null ||
        current == null ||
        _localRepeat(status) == null ||
        received.length != items.length ||
        !const [
          CastMediaPlayerState.playing,
          CastMediaPlayerState.buffering,
          CastMediaPlayerState.paused,
        ].contains(status?.playerState)) {
      return false;
    }
    final ids = <int>{};
    for (final (index, item) in received.indexed) {
      final media = item.mediaInformation;
      final id = item.itemId;
      if (id == null ||
          id <= 0 ||
          !ids.add(id) ||
          media.contentId != items[index].mediaInformation.contentId ||
          media.customData?[ownerKey] != token ||
          media.customData?[occurrenceKey] != index.toString()) {
        return false;
      }
    }
    return received[current].itemId == status?.currentItemId;
  }

  bool stopAcknowledged(GoggleCastMediaStatus? status) =>
      _mediaSessionId != null &&
      status?.mediaSessionID == _mediaSessionId &&
      status?.playerState == CastMediaPlayerState.idle &&
      status?.idleReason == GoogleCastMediaIdleReason.cancelled;

  Future<bool> handoff({
    required MusicTransferOffer offer,
    required bool Function() current,
    required GoggleCastMediaStatus? Function() status,
    required Stream<GoggleCastMediaStatus?> statuses,
    required Stream<void> invalidated,
    required Future<void> Function(List<GoogleCastQueueItem>, GoogleCastQueueLoadOptions) load,
    required Future<void> Function() play,
    List<GoogleCastQueueItem> Function()? receiverItems,
    Stream<List<GoogleCastQueueItem>>? queueItems,
    Future<void> Function(List<GoogleCastQueueItem>, {int? beforeItemWithId})? insert,
    Future<bool> Function(GoggleCastMediaStatus)? armRepeat,
    required Future<bool> Function(MusicTransferOffer) finish,
  }) async {
    bool valid() => current() && authorized();
    if (!valid()) return false;
    final batches = _batches(offer.snapshot.position);
    if (batches.isEmpty) return false;
    if (batches.length > 1 && (receiverItems == null || queueItems == null || insert == null)) return false;
    final currentBatchIndex = batches.indexWhere(
      (batch) => cursor >= batch.start && cursor < batch.start + batch.items.length,
    );
    if (currentBatchIndex < 0) return false;
    final currentBatch = batches[currentBatchIndex];
    await loadAcknowledgedCastMedia(
      statuses: statuses,
      invalidated: invalidated,
      acknowledge: (value) => valid() && acknowledges(value, CastMediaPlayerState.paused),
      load: () => load(currentBatch.items, options(offer.snapshot.position, startIndex: cursor - currentBatch.start)),
    );
    final loaded = status();
    if (!valid() || !acknowledges(loaded, CastMediaPlayerState.paused)) return false;
    _mediaSessionId = loaded!.mediaSessionID;
    if (batches.length > 1) {
      final loadedOccurrences = [
        for (var index = currentBatch.start; index < currentBatch.start + currentBatch.items.length; index++) index,
      ];
      await _waitForQueueItems(
        occurrences: loadedOccurrences,
        receiverItems: receiverItems!,
        queueItems: queueItems!,
        invalidated: invalidated,
        current: valid,
      );
      for (final batchIndex in List.generate(currentBatchIndex, (index) => currentBatchIndex - index - 1)) {
        if (!valid()) return false;
        final anchor = receiverItems().firstOrNull?.itemId;
        if (anchor == null || anchor <= 0) return false;
        final batch = batches[batchIndex];
        final occurrences = [for (var index = batch.start; index < batch.start + batch.items.length; index++) index];
        await insert!(batch.items, beforeItemWithId: anchor);
        await _waitForQueueItems(
          occurrences: [...occurrences, ...loadedOccurrences],
          receiverItems: receiverItems,
          queueItems: queueItems,
          invalidated: invalidated,
          current: valid,
        );
        loadedOccurrences.insertAll(0, occurrences);
      }
      for (var batchIndex = currentBatchIndex + 1; batchIndex < batches.length; batchIndex++) {
        if (!valid()) return false;
        final batch = batches[batchIndex];
        final occurrences = [for (var index = batch.start; index < batch.start + batch.items.length; index++) index];
        await insert!(batch.items);
        await _waitForQueueItems(
          occurrences: [...loadedOccurrences, ...occurrences],
          receiverItems: receiverItems,
          queueItems: queueItems,
          invalidated: invalidated,
          current: valid,
        );
        loadedOccurrences.addAll(occurrences);
      }
      if (loadedOccurrences.length != items.length || !canReturn(status(), receiverItems())) return false;
    }
    if (_repeat != GoogleCastMediaRepeatMode.off) {
      if (armRepeat == null ||
          !await armRepeat(loaded) ||
          !valid() ||
          !acknowledges(status(), CastMediaPlayerState.paused)) {
        return false;
      }
    }
    if (offer.snapshot.playing) {
      await loadAcknowledgedCastMedia(
        statuses: statuses,
        invalidated: invalidated,
        acknowledge: (value) => valid() && acknowledges(value, CastMediaPlayerState.playing),
        load: play,
      );
      if (!valid() || !acknowledges(status(), CastMediaPlayerState.playing)) return false;
    }
    return finish(offer);
  }

  Future<bool> returnToLocal({
    required bool Function() current,
    required GoggleCastMediaStatus? Function() status,
    required Stream<GoggleCastMediaStatus?> statuses,
    required Stream<void> invalidated,
    required List<GoogleCastQueueItem> Function() receiverItems,
    required Duration Function() position,
    required Future<void> Function() pause,
    required Future<void> Function() resume,
    required Future<PreparedMusicDeviceTransfer?> Function(MusicTransferSnapshot snapshot, bool Function() current)
    prepare,
  }) async {
    final start = status();
    final index = _occurrence(start);
    final repeat = _localRepeat(start);
    if (index == null || repeat == null || !current() || !authorized() || !canReturn(start, receiverItems())) {
      return false;
    }
    final wasPlaying =
        start?.playerState == CastMediaPlayerState.playing || start?.playerState == CastMediaPlayerState.buffering;
    if (!wasPlaying && start?.playerState != CastMediaPlayerState.paused) return false;
    bool sameOccurrence(GoggleCastMediaStatus? value) => _occurrence(value) == index && _localRepeat(value) == repeat;
    bool owned() => current() && authorized() && sameOccurrence(status()) && canReturn(status(), receiverItems());
    bool paused() => owned() && status()?.playerState == CastMediaPlayerState.paused;

    var frozen = false;
    var accepted = false;
    final queue = _snapshot.queue;
    final commit = await prepare(
      MusicTransferSnapshot(
        queue: MusicQueueState(
          items: queue.items,
          order: queue.order,
          cursor: index,
          shuffled: queue.shuffled,
          repeatMode: repeat,
        ),
        position: Duration.zero,
        playing: false,
        playContext: _snapshot.playContext,
      ),
      () => frozen ? paused() : owned(),
    );
    if (commit == null || !owned()) return false;
    try {
      if (wasPlaying) {
        final state = status()?.playerState;
        if (state != CastMediaPlayerState.playing && state != CastMediaPlayerState.buffering) return false;
        await loadAcknowledgedCastMedia(
          statuses: statuses,
          invalidated: invalidated,
          acknowledge: (value) =>
              current() && authorized() && sameOccurrence(value) && value?.playerState == CastMediaPlayerState.paused,
          load: pause,
        );
      }
      if (!paused()) return false;
      frozen = true;
      final playhead = position();
      if (playhead < Duration.zero || playhead > const Duration(hours: 24)) return false;
      accepted = await commit(playhead, wasPlaying);
      return accepted;
    } finally {
      if (frozen && wasPlaying && !accepted && paused()) {
        await resume().timeout(const Duration(seconds: 5));
      }
    }
  }

  static Future<CastMusicQueue> prepare(
    MusicTransferSnapshot snapshot, {
    required MultiServerManager manager,
    required String token,
    required bool Function() current,
  }) async {
    snapshot.toJson(itemLimit: maxTracks);
    final queue = snapshot.queue;
    if (queue.order.length > maxTracks) throw StateError('Receiver queue exceeds the occurrence limit');
    final tracks = [for (final index in queue.order) queue.items[index]];
    if (tracks.isEmpty) throw StateError('Receiver queue is empty');
    final sources = <ServerId, ({MediaServerClient client, Object? authentication, String account})>{};
    for (final track in tracks) {
      final id = ServerId(track.serverId!);
      final client = manager.getClient(id);
      if (client == null || client.backend != track.backend || client.isOfflineMode || !manager.isServerVisible(id)) {
        throw StateError('Receiver queue contains an unavailable music source');
      }
      sources[id] = (
        client: client,
        authentication: client.authenticationSessionId,
        account: musicAccountScope(client),
      );
    }

    bool authorized() => sources.entries.every((entry) {
      final client = entry.value.client;
      return identical(manager.getClient(entry.key), client) &&
          identical(client.authenticationSessionId, entry.value.authentication) &&
          musicAccountScope(client) == entry.value.account &&
          manager.isServerVisible(entry.key) &&
          !client.isOfflineMode;
    });

    void verify() {
      if (!current() || !authorized()) throw StateError('Receiver queue source changed');
    }

    final resolved = <String, Future<Uri>>{};
    final items = List<GoogleCastQueueItem?>.filled(tracks.length, null);
    var nextIndex = 0;
    var interrupted = false;
    Future<void> resolveWorker() async {
      while (!interrupted) {
        final index = nextIndex++;
        if (index >= tracks.length) return;
        try {
          verify();
          final track = tracks[index];
          final client = sources[ServerId(track.serverId!)]!.client;
          final uri = await resolved.putIfAbsent(track.globalKey, () => _resolve(client, track));
          verify();
          items[index] = GoogleCastQueueItem(
            autoPlay: index != queue.cursor,
            mediaInformation: GoogleCastMediaInformation(
              contentId: 'pleazyng:$token:$index',
              contentUrl: uri,
              contentType: castMusicContentType(uri, container: track.mediaVersions?.firstOrNull?.container),
              streamType: CastMediaStreamType.buffered,
              duration: track.durationMs == null ? null : Duration(milliseconds: track.durationMs!),
              metadata: GoogleCastGenericMediaMetadata(title: track.displayTitle, subtitle: track.trackArtistTitle),
              customData: {ownerKey: token, occurrenceKey: index.toString()},
            ),
          );
        } catch (_) {
          interrupted = true;
          rethrow;
        }
      }
    }

    final workerCount = resolveConcurrency < tracks.length ? resolveConcurrency : tracks.length;
    await Future.wait(List.generate(workerCount, (_) => resolveWorker()));
    final preparedItems = items.cast<GoogleCastQueueItem>();
    final prepared = CastMusicQueue._(List.unmodifiable(preparedItems), snapshot, token, authorized, {
      for (final source in sources.entries) source.key.value: source.value.account,
    });
    prepared._batches(snapshot.position);
    return prepared;
  }

  static Future<Uri> _resolve(MediaServerClient client, MediaItem track) async {
    final target = await client.resolveExternalPlayback(track);
    final uri = target == null ? null : Uri.tryParse(target.url);
    if (target == null ||
        target.partTimeline != null ||
        target.url.length > 8192 ||
        uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment) {
      throw StateError('Track has no standalone Cast stream');
    }
    return uri;
  }
}

Future<void> dispatchCastQueue(
  List<GoogleCastQueueItem> items,
  GoogleCastQueueLoadOptions options, {
  required bool android,
}) async {
  final channel = MethodChannel(
    android ? 'com.felnanuke.google_cast.remote_media_client' : 'google_cast.remote_media_client',
  );
  await channel.invokeMethod<Object?>('queueLoadItems', {
    (android ? 'queueItems' : 'items'): [
      for (final item in items) {...item.toMap(), if (android) 'autoPlay': item.autoPlay},
    ],
    'options': options.toMap(android: android),
  });
}
