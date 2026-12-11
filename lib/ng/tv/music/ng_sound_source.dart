import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../i18n/strings.g.dart';
import '../../../services/music/music_audio_policy.dart';
import '../../../services/music/music_experience.dart';
import '../../../services/music/music_playback_service.dart';
import '../../../utils/app_logger.dart';
import '../../../widgets/music/audio_output_panel.dart';
import '../../../widgets/music/music_headphone_picker.dart';
import '../../core/music/ng_sound_model.dart';
import '../debug/ng_legacy_detector.dart';

/// The music sound settings over Keith's audio policy (his `MusicAudioScreen`, move for move).
class AppNgSoundSource extends ChangeNotifier implements NgSoundSource {
  AppNgSoundSource(this._context)
    : _music = _context.read<MusicPlaybackService>(),
      _experience = _context.read<MusicExperience>() {
    final audio = _audio;
    _policy = audio?.audioPolicy ?? const MusicAudioPolicy();
    _apply(_policy);
  }

  final BuildContext _context;
  final MusicPlaybackService _music;
  final MusicExperience _experience;
  late MusicAudioPolicy _policy;
  List<double> _bands = [];
  MusicLeveling _leveling = MusicLeveling.off;
  double _preamp = 0;
  int _rate = 0, _cache = 64, _buffer = 120, _prefetch = 256;
  bool _exclusive = false, _prefetchWifiOnly = true, _busy = false, _saved = false, _disposed = false;
  String _output = 'auto';
  String _graphicEq = '';
  String? _error;
  List<Map<String, dynamic>> _presets = [];
  Map<String, String> _outputs = const {'auto': 'auto'};

  MusicAudioControls? get _audio => _music is MusicAudioControls ? _music as MusicAudioControls : null;

  void _apply(MusicAudioPolicy p) {
    _policy = p;
    _bands = List.of(p.bands);
    _preamp = p.preampDb;
    _leveling = p.leveling;
    _rate = p.sampleRate;
    _exclusive = p.exclusive;
    _output = p.output;
    _cache = p.cacheMiB;
    _buffer = p.bufferSeconds;
    _prefetch = p.prefetchMiB;
    _prefetchWifiOnly = p.prefetchWifiOnly;
  }

  void _tick() {
    if (!_disposed) notifyListeners();
  }

  void _edit(void Function() change) {
    change();
    _saved = false;
    _tick();
  }

  @override
  NgSoundSnapshot get snapshot => NgSoundSnapshot(
    hasAudio: _audio != null,
    bands: List.unmodifiable(_bands),
    preamp: _preamp,
    leveling: _leveling.name,
    presets: [for (final p in _presets) p['name'] as String? ?? ''],
    sampleRate: _rate,
    exclusive: _exclusive,
    output: _output,
    outputs: _outputs,
    cacheMiB: _cache,
    bufferSeconds: _buffer,
    prefetchMiB: _prefetch,
    prefetchWifiOnly: _prefetchWifiOnly,
    canClearCache: _music is MusicCacheControls,
    busy: _busy,
    error: _error,
    saved: _saved,
    graphicEq: _graphicEq,
  );

  @override
  Future<void> load() async {
    final values = await _experience.store.documents('eqPreset');
    final outputs = await _audio?.availableAudioOutputs() ?? const {'auto': 'auto'};
    if (_disposed) return;
    _presets = values;
    _outputs = outputs;
    _tick();
  }

  @override
  void setBand(int index, double db) => _edit(() => _bands[index] = db.clamp(-12.0, 12.0).toDouble());
  @override
  void setPreamp(double db) => _edit(() => _preamp = db.clamp(-24.0, 0.0).toDouble());
  @override
  void setLeveling(String mode) => _edit(() => _leveling = MusicLeveling.values.byName(mode));
  @override
  void setBuiltIn(String id) {
    final bands = ngEqBuiltIns[id];
    if (bands != null) _edit(() => _bands = List.of(bands));
  }

  @override
  void setSaved(int index) {
    if (index < 0 || index >= _presets.length) return;
    try {
      _edit(() => _apply(MusicAudioPolicy.fromJson(Map<String, dynamic>.from(_presets[index]['policy'] as Map))));
    } catch (error) {
      appLogger.w('Could not read the preset', error: error);
      _error = t.musicExperience.error;
      _tick();
    }
  }

  @override
  void setSampleRate(int hz) => _edit(() => _rate = hz);
  @override
  void setExclusive(bool on) => _edit(() => _exclusive = on);
  @override
  void setOutput(String value) => _edit(() => _output = value.trim().isEmpty ? 'auto' : value.trim());
  @override
  void setCache(int mib) => _edit(() => _cache = mib.clamp(8, 512));
  @override
  void setPrefetch(int mib) => _edit(() => _prefetch = mib.clamp(0, 2048));
  @override
  void setPrefetchWifiOnly(bool on) => _edit(() => _prefetchWifiOnly = on);
  @override
  void setBuffer(int seconds) => _edit(() => _buffer = seconds.clamp(5, 600));
  @override
  void setGraphicEq(String text) {
    _graphicEq = text;
    _tick();
  }

  @override
  void applyGraphicEq() {
    try {
      _edit(() => _bands = MusicAudioPolicy.parseGraphicEq(_graphicEq));
    } catch (_) {
      _error = t.musicExperience.error;
      _tick();
    }
  }

  @override
  void reset() => _edit(() => _apply(const MusicAudioPolicy()));

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    _busy = true;
    _error = null;
    _tick();
    try {
      await action();
    } catch (error) {
      appLogger.w('Music sound failed', error: error);
      _error = t.musicExperience.error;
    } finally {
      _busy = false;
      _tick();
    }
  }

  @override
  Future<void> save({String? presetName}) => _run(() async {
    final policy = MusicAudioPolicy(
      leveling: _leveling,
      bands: List.of(_bands),
      preampDb: _preamp,
      sampleRate: _rate,
      exclusive: _exclusive,
      output: _output,
      cacheMiB: _cache,
      bufferSeconds: _buffer,
      prefetchMiB: _prefetch,
      prefetchWifiOnly: _prefetchWifiOnly,
    );
    await _audio?.setAudioPolicy(policy);
    final name = presetName?.trim() ?? '';
    if (name.isNotEmpty) {
      await _experience.store.saveDocument('eqPreset', name, {'name': name, 'policy': policy.toJson()});
      _presets = await _experience.store.documents('eqPreset');
    }
    _saved = true;
  });

  @override
  Future<void> assignOutput({bool remove = false}) => _run(() async {
    await _audio?.setOutputEqualizer(
      _output,
      remove ? null : MusicAudioPolicy(bands: List.of(_bands), preampDb: _preamp),
    );
    _saved = true;
  });

  @override
  Future<void> previewOutput() => _run(() async {
    final eq = await _audio?.outputEqualizer(_output);
    if (eq == null) throw StateError('No curve for this output');
    _bands = List.of(eq.bands);
    _preamp = eq.preampDb;
  });

  @override
  Future<void> clearCache() => _run(() async {
    final music = _music;
    if (music is MusicCacheControls) await (music as MusicCacheControls).clearPrefetchCache();
  });

  @override
  Future<void> pickHeadphone(BuildContext context) async {
    final preset = await pickMusicHeadphone(context);
    if (_disposed || preset == null) return;
    _edit(() {
      _bands = List.of(preset.bands);
      _preamp = 0;
    });
  }

  @override
  Future<void> openOutputPanel(BuildContext context) async {
    final audio = _audio;
    if (audio == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => NgLegacy(
          name: 'MusicAudioOutputPanel',
          child: Scaffold(
            appBar: AppBar(title: Text(t.videoSettings.audioOutput)),
            body: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                MusicAudioOutputPanel(
                  audio: audio,
                  current: () => !_disposed && identical(_music, _context.read<MusicPlaybackService>()),
                  onAutomaticOutput: () => _edit(() {
                    _output = 'auto';
                    _exclusive = false;
                    _rate = 0;
                  }),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
