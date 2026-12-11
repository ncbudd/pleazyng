import 'package:flutter/widgets.dart';

/// The ten band centre labels of the equaliser, as the board draws them.
const ngEqBandLabels = ['31', '62', '125', '250', '500', '1k', '2k', '4k', '8k', '16k'];

/// The built-in curves (dB per band). Flat is Keith's default; the others are common starting points.
const Map<String, List<double>> ngEqBuiltIns = {
  'flat': [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
  'warm': [3, 3, 2, 1, 0, 0, -1, -1, -2, -3],
  'speech': [-3, -2, -1, 1, 3, 3, 2, 1, 0, -1],
  'bass': [6, 5, 4, 2, 0, 0, 0, 0, 0, 0],
};

@immutable
class NgSoundSnapshot {
  const NgSoundSnapshot({
    this.hasAudio = true,
    this.bands = const [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    this.preamp = 0,
    this.leveling = 'off',
    this.presets = const [],
    this.sampleRate = 0,
    this.exclusive = false,
    this.output = 'auto',
    this.outputs = const {'auto': 'auto'},
    this.cacheMiB = 64,
    this.bufferSeconds = 120,
    this.prefetchMiB = 256,
    this.prefetchWifiOnly = true,
    this.canClearCache = false,
    this.busy = false,
    this.error,
    this.saved = false,
    this.graphicEq = '',
  });

  /// False when this build's player has no audio controls (the page then only shows the saved values).
  final bool hasAudio;
  final List<double> bands;
  final double preamp;

  /// `off`, `track`, `album` or `automatic`.
  final String leveling;

  /// The saved presets' names.
  final List<String> presets;
  final int sampleRate;
  final bool exclusive;
  final String output;
  final Map<String, String> outputs;
  final int cacheMiB;
  final int bufferSeconds;
  final int prefetchMiB;
  final bool prefetchWifiOnly;
  final bool canClearCache;
  final bool busy;
  final String? error;
  final bool saved;
  final String graphicEq;
}

/// The music sound settings over Keith's audio policy: leveling, the ten-band equaliser, the output, rates and
/// caches, saved presets, AutoEQ and the per-output curve. Tests pass a fake.
abstract interface class NgSoundSource implements Listenable {
  NgSoundSnapshot get snapshot;

  Future<void> load();
  void setBand(int index, double db);
  void setPreamp(double db);
  void setLeveling(String mode);
  void setBuiltIn(String id);
  void setSaved(int index);
  void setSampleRate(int hz);
  void setExclusive(bool on);
  void setOutput(String value);
  void setCache(int mib);
  void setPrefetch(int mib);
  void setPrefetchWifiOnly(bool on);
  void setBuffer(int seconds);
  void setGraphicEq(String text);
  void applyGraphicEq();
  void reset();

  /// Applies the settings to the player; with [presetName] also saves them as a preset.
  Future<void> save({String? presetName});
  Future<void> assignOutput({bool remove = false});
  Future<void> previewOutput();
  Future<void> clearCache();

  /// Keith's headphone (AutoEQ) catalogue picker.
  Future<void> pickHeadphone(BuildContext context);

  /// Keith's output panel (devices, bit-perfect) in his own page.
  Future<void> openOutputPanel(BuildContext context);
}
