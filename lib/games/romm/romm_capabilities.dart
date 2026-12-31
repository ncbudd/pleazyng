import 'romm_models.dart';

class RommCapabilities {
  const RommCapabilities({
    this.platformVersions = const {},
    this.streams = const [],
    this.platforms = const [],
    this.observedAt,
  });
  final Map<String, dynamic> platformVersions;
  final List<Map<String, dynamic>> streams, platforms;
  final DateTime? observedAt;

  bool get fresh {
    if (observedAt == null) {
      return false;
    }
    final age = DateTime.now().difference(observedAt!);
    return !age.isNegative && age < const Duration(minutes: 5);
  }

  String slug(RommGame game) {
    final mapped = rommString(platformVersions[game.platform], 128);
    return mapped.isEmpty ? game.platform : mapped;
  }

  List<RommStreamRoute> routes(RommGame game, {required bool receiverAvailable}) {
    final platform = slug(game);
    if (!game.onServer || platform.isEmpty) {
      return const [];
    }
    final reason = !receiverAvailable
        ? 'romm.receiverUnavailable'
        : !fresh
        ? 'romm.refreshBeforePlay'
        : '';
    final emulators = {
      for (final stream in streams)
        if (stream['platform'] == platform) rommString(stream['emulator'], 128),
    };
    return [for (final emulator in emulators) RommStreamRoute(serverEmulator: emulator, reason: reason)];
  }

  // Keep just enough metadata to show filters and inactive stream choices.
  // A live refresh must supply session capabilities before the player opens.
  Map<String, dynamic> toJson() => {
    'platformVersions': {
      for (final entry in platformVersions.entries)
        if (entry.value is String) entry.key: entry.value,
    },
    'streams': [
      for (final stream in streams)
        {'platform': rommString(stream['platform'], 128), 'emulator': rommString(stream['emulator'], 128)},
    ],
    'platforms': [
      for (final platform in platforms)
        {'id': rommInt(platform['id']), 'display_name': rommString(platform['display_name'] ?? platform['name'], 100)},
    ],
  };

  factory RommCapabilities.cached(Map<String, dynamic> j) => RommCapabilities(
    platformVersions: rommMap(j['platformVersions'] ?? rommMap(j['config'])['PLATFORMS_VERSIONS']),
    streams: rommList(j['streams']).take(500).map(rommMap).toList(),
    platforms: rommList(j['platforms']).take(1000).map(rommMap).toList(),
  );
}
