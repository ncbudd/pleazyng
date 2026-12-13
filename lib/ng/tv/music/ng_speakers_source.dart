import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../i18n/strings.g.dart';
import '../../../providers/companion_remote_provider.dart';
import '../../../providers/multi_server_provider.dart';
import '../../../services/base_peer_service.dart';
import '../../../services/cast_media_service.dart';
import '../../../services/companion_remote/companion_remote_host_controller.dart';
import '../../../services/companion_remote/remote_pairing_store.dart';
import '../../../services/music/music_device_controller.dart';
import '../../../services/music/music_device_link.dart';
import '../../../services/music/music_playback_output.dart';
import '../../../services/music/music_playback_service.dart';
import '../../../utils/app_logger.dart';
import '../../../widgets/companion_remote/remote_pairing_dialog.dart';
import '../../../widgets/music/music_device_picker.dart';
import '../../../screens/music/music_group_screen.dart';
import '../theme/ng_classic_theme.dart';
import '../../core/music/ng_speakers_model.dart';

/// The Play on data over Keith's device session: the companion remote provider (nearby and remembered devices,
/// pairing, the move) and the cast route. The logic is his picker's, move for move; this only reshapes it into rows.
class AppNgSpeakersSource extends ChangeNotifier implements NgSpeakersSource {
  AppNgSpeakersSource(BuildContext context)
    : _companion = context.read<CompanionRemoteProvider?>(),
      _music = context.read<MusicPlaybackService?>() {
    _companion?.addListener(_changed);
    _music?.addListener(_changed);
    _cryptoContext = context;
  }

  final CompanionRemoteProvider? _companion;
  final MusicPlaybackService? _music;
  late final BuildContext _cryptoContext;
  StreamSubscription<List<DiscoveredHost>>? _discovery;
  List<DiscoveredHost> _nearby = const [];
  List<DiscoveredHost> _remembered = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;
  bool _disposed = false;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  MusicOutputControls? get _outputs {
    final music = _music;
    return music is MusicOutputControls ? music as MusicOutputControls : null;
  }

  @override
  Future<void> reload() async {
    final companion = _companion;
    if (companion == null) {
      _loading = false;
      _changed();
      return;
    }
    try {
      if (!companion.isCryptoReady) await ensureCompanionRemoteCryptoFromContext(_cryptoContext);
      final remembered = await companion.rememberedMusicDevices();
      if (_disposed) return;
      await _discovery?.cancel();
      _discovery = companion.discoverMusicDevices()?.listen((devices) {
        _nearby = devices;
        _changed();
      });
      _remembered = remembered;
      _loading = false;
      if (!companion.isCryptoReady) _error = t.musicDevices.moveFailed;
    } catch (error) {
      appLogger.w('Speakers: could not start', error: error);
      _loading = false;
      _error = t.musicDevices.moveFailed;
    }
    _changed();
  }

  @override
  NgSpeakersSnapshot get snapshot {
    final companion = _companion;
    final active = companion?.musicDevices?.active;
    final activeName = active?.name ?? _outputs?.remoteOutputName;
    final paired = companion?.pairedMusicDevice;
    final ids = _nearby.map((h) => '${h.authContextId}:${h.clientId}').toSet();
    final remembered = _remembered.where((h) => !ids.contains('${h.authContextId}:${h.clientId}'));
    NgSpeaker host(DiscoveredHost h, NgSpeakerKind kind) => NgSpeaker(
      id: '${h.authContextId}:${h.clientId}',
      name: h.name,
      kind: kind,
      detail: h.platform.isEmpty ? null : h.platform,
      chosen: activeName != null && activeName == h.name,
    );
    return NgSpeakersSnapshot(
      loading: _loading,
      busy: _busy || (companion?.musicDeviceBusy ?? false),
      error: _error,
      reconnecting: active != null && !active.connected,
      canCast: CastMediaService.isSupportedPlatform && _outputs != null,
      canSync: (companion?.canManageMusicGroups ?? false) && _outputs?.remoteOutputName == null,
      canPick: _music?.currentTrack != null,
      speakers: [
        NgSpeaker(
          id: 'this',
          name: t.musicDevices.thisDevice,
          kind: NgSpeakerKind.thisDevice,
          chosen: activeName == null,
        ),
        if (paired != null && paired.connected)
          NgSpeaker(id: 'paired', name: paired.name, kind: NgSpeakerKind.paired, chosen: identical(active, paired)),
        for (final h in _nearby) host(h, NgSpeakerKind.nearby),
        for (final h in remembered) host(h, NgSpeakerKind.remembered),
      ],
    );
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    _busy = true;
    _error = null;
    _changed();
    try {
      await action();
    } catch (error) {
      appLogger.w('Speakers: move failed', error: error);
      _error = t.musicDevices.moveFailed;
    } finally {
      _busy = false;
      _changed();
    }
  }

  Future<void> _move(MusicDeviceLink? target) async {
    final companion = _companion;
    final music = _music;
    if (companion == null || music == null || music.currentTrack == null) return;
    if (target == null && music is MusicOutputControls && companion.musicDevices?.active == null) {
      final outputs = music as MusicOutputControls;
      if (outputs.remoteOutputName != null && !await outputs.selectOutput(null)) {
        throw StateError('Local audio output unavailable');
      }
    }
    final result = await companion.playMusicOn(target);
    _error = switch (result) {
      MusicDeviceMoveResult.completed => null,
      MusicDeviceMoveResult.rejected => t.musicDevices.moveFailed,
      MusicDeviceMoveResult.uncertain => t.musicDevices.uncertain,
    };
  }

  Future<void> _connect(BuildContext context, Future<MusicDeviceLink> Function(String? code) connect) async {
    MusicDeviceLink target;
    try {
      target = await connect(null);
    } catch (error) {
      if (error is! RemotePairingRequired && !(error is PeerError && error.type == PeerErrorType.authFailed)) {
        rethrow;
      }
      if (!context.mounted) return;
      final code = await RemotePairingDialog.show(context);
      if (code == null) return;
      target = await connect(code);
    }
    _remembered = await _companion?.rememberedMusicDevices() ?? _remembered;
    await _move(target);
  }

  DiscoveredHost? _hostFor(String id) {
    for (final h in [..._nearby, ..._remembered]) {
      if ('${h.authContextId}:${h.clientId}' == id) return h;
    }
    return null;
  }

  @override
  Future<void> choose(BuildContext context, NgSpeaker speaker) => _run(() async {
    final companion = _companion;
    if (companion == null) return;
    switch (speaker.kind) {
      case NgSpeakerKind.thisDevice:
        await _move(null);
      case NgSpeakerKind.paired:
        final paired = companion.pairedMusicDevice;
        if (paired != null) await _move(paired);
      case NgSpeakerKind.nearby:
      case NgSpeakerKind.remembered:
        final host = _hostFor(speaker.id);
        if (host != null) await _connect(context, (code) => companion.connectMusicDevice(host, pairingCode: code));
    }
  });

  @override
  Future<void> forget(NgSpeaker speaker) => _run(() async {
    final companion = _companion;
    final host = _hostFor(speaker.id);
    if (companion == null || host == null) return;
    await companion.forgetMusicDevice(host);
    _remembered = await companion.rememberedMusicDevices();
  });

  @override
  Future<void> cast(BuildContext context) => _run(() async {
    final companion = _companion;
    final music = _music;
    if (companion == null || music is! MusicOutputControls || music?.currentTrack == null) return;
    final receiver = await CastMediaService.instance.connectMusicOutput(
      context,
      context.read<MultiServerProvider>().serverManager,
    );
    if (receiver == null) return;
    if (music!.currentTrack == null ||
        (companion.musicDevices?.active != null &&
            await companion.playMusicOn(null) != MusicDeviceMoveResult.completed)) {
      await receiver.player.dispose();
      return;
    }
    companion.leaveMusicGroup();
    if (!await (music as MusicOutputControls).selectOutput(receiver)) {
      throw StateError('Cast receiver unavailable');
    }
  });

  @override
  Future<void> sync(BuildContext context) async {
    final themed = ngClassicThemed(context, const MusicGroupScreen());
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => themed));
  }

  @override
  Future<void> advanced(BuildContext context) => showMusicDevicePicker(context);

  @override
  void dispose() {
    _disposed = true;
    _companion?.removeListener(_changed);
    _music?.removeListener(_changed);
    unawaited(_discovery?.cancel());
    _companion?.stopMusicDiscovery();
    super.dispose();
  }
}
