import 'romm_models.dart';

class RommCapabilities {
  const RommCapabilities({
    this.version = '',
    this.config = const {},
    this.streams = const [],
    this.platforms = const [],
    this.observedAt,
  });
  final Map<String, dynamic> config;
  final String version;
  final List<Map<String, dynamic>> streams, platforms;
  final DateTime? observedAt;
  bool get fresh {
    if (observedAt == null) {
      return false;
    }
    final age = DateTime.now().difference(observedAt!);
    return !age.isNegative && age < const Duration(minutes: 5);
  }

  String slug(RommGame game) => rommString(rommMap(config['PLATFORMS_VERSIONS'])[game.platform], 128).isEmpty
      ? game.platform
      : rommString(rommMap(config['PLATFORMS_VERSIONS'])[game.platform], 128);
  List<RommRoute> routes(RommGame game, {required bool browserAvailable}) {
    if (!game.hasBytes) {
      return const [];
    }
    final platform = slug(game);
    final result = <RommRoute>[];
    for (final stream in streams.where((s) => s['platform'] == platform)) {
      result.add(
        RommRoute(
          core: rommString(stream['emulator'], 128),
          available: browserAvailable && fresh,
          reason: !browserAvailable
              ? 'romm.browserUnavailable'
              : !fresh
              ? 'romm.refreshBeforePlay'
              : '',
        ),
      );
    }
    return result;
  }

  Map<String, dynamic> toJson() => {
    'version': version,
    'config': config,
    'streams': streams,
    'platforms': platforms,
  }; // Cached capabilities never claim freshness.
  factory RommCapabilities.cached(Map<String, dynamic> j) => RommCapabilities(
    version: rommString(j['version'], 64),
    config: rommMap(j['config']),
    streams: rommList(j['streams']).take(500).map(rommMap).toList(),
    platforms: rommList(j['platforms']).take(1000).map(rommMap).toList(),
  );
}
