import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/product/product_capabilities.dart';

void main() {
  test('Apple Store exclusions survive even a positive native receiver probe', () {
    for (final platform in ['ios', 'tvos', 'macos']) {
      final store = ProductEdition(platform: platform, channel: 'appleStore');
      final direct = ProductEdition(platform: platform, channel: 'direct');
      for (final feature in [
        ProductFeature.gameLibrary,
        ProductFeature.moonlight,
        ProductFeature.steamRemotePlay,
        ProductFeature.localIptvRecording,
        ProductFeature.unattendedDvr,
      ]) {
        final result = ProductCapabilities.evaluate(feature, store, runtime: ProductRuntimeAvailability.ready);
        expect(result.availability, ProductAvailability.restricted);
        expect(result.canConfigure, isFalse);
        expect(result.runtime, ProductRuntimeAvailability.unavailable);
        expect(ProductCapabilities.evaluate(feature, direct).canConfigure, isTrue);
      }
      expect(ProductCapabilities.evaluate(ProductFeature.downloads, store).canConfigure, isTrue);
    }
  });

  test('media server outages cannot change independent library inclusion', () {
    const edition = ProductEdition(platform: 'linux', channel: 'direct');
    final unreachable = ProductCapabilities.evaluate(
      ProductFeature.independentLibraries,
      edition,
      runtime: ProductRuntimeAvailability.unavailable,
    );
    expect(unreachable.canConfigure, isTrue);
    expect(unreachable.availability, ProductAvailability.included);
    expect(unreachable.runtime, ProductRuntimeAvailability.unavailable);
  });

  test('Saved console games and transport recording are limited to their actual backends', () {
    for (final platform in ['ps5', 'switch2', 'xboxSeriesS', 'xboxSeriesX']) {
      final edition = ProductEdition(platform: platform, channel: 'direct');
      final games = ProductCapabilities.evaluate(ProductFeature.gameLibrary, edition);
      expect(games.availability, ProductAvailability.limited);
      expect(games.limits['maxGames'], 256);
      expect(games.limits['emulators'], isFalse);
      final recording = ProductCapabilities.evaluate(ProductFeature.localIptvRecording, edition);
      expect(recording.backend, 'console-mpegts');
      expect(recording.limits['timeShift'], isFalse);
      expect(recording.limits['maxMiB'], 4095);
      expect(recording.limits['clearHlsTs'], isTrue);
      expect(recording.limits['maxStartDelayMinutes'], 1440);
    }
  });

  test('Separate clients can save sources without a server connection', () {
    for (final edition in const [
      ProductEdition(platform: 'vega', channel: 'amazon'),
      ProductEdition(platform: 'browser', channel: 'web'),
      ProductEdition(platform: 'roku', channel: 'rokuStore'),
      ProductEdition(platform: 'harmonyos', channel: 'harmonyStore'),
    ]) {
      final media = ProductCapabilities.evaluate(ProductFeature.independentLibraries, edition);
      expect(media.availability, ProductAvailability.limited);
      expect(media.limits['maxSources'], greaterThan(0));
      expect(media.runtime, ProductRuntimeAvailability.unknown);
      final dvr = ProductCapabilities.evaluate(ProductFeature.unattendedDvr, edition);
      expect(dvr.backend, 'jellyfin-emby-dvr');
      expect(dvr.limits['series'], isFalse);
      expect(dvr.requirement, 'recordingServer');
      expect(dvr.runtime, ProductRuntimeAvailability.unknown);
    }
    const vega = ProductEdition(platform: 'vega', channel: 'direct');
    for (final feature in [ProductFeature.moonlight, ProductFeature.steamRemotePlay]) {
      final game = ProductCapabilities.evaluate(feature, vega);
      expect(game.requirement, 'gateway');
      expect(game.limits['directPairing'], isFalse);
    }
  });

  test('HarmonyOS source presence does not inherit Flutter client features', () {
    const edition = ProductEdition(platform: 'harmonyos', channel: 'harmonyStore');
    final downloads = ProductCapabilities.evaluate(ProductFeature.downloads, edition);
    final recording = ProductCapabilities.evaluate(ProductFeature.localIptvRecording, edition);
    expect(recording.backend, 'harmony-transport-stream');
    expect(recording.requirement, 'awakeDevice');
    expect(recording.limits['maxMiB'], 32);
    expect(recording.limits['clearHlsTs'], isTrue);
    expect(recording.limits['maxStartDelayMinutes'], 1440);
    expect(recording.limits['timeShift'], isFalse);
    expect(downloads.backend, 'harmony-offline-files');
    expect(downloads.limits['maxFileMiB'], 32);
    final room = ProductCapabilities.evaluate(ProductFeature.watchTogether, edition);
    expect(room.backend, 'harmony-openwatchparty');
    expect(room.limits['normalSpeedOnly'], isTrue);
    expect(ProductCapabilities.evaluate(ProductFeature.podcastBackground, edition).canConfigure, isFalse);
    expect(ProductCapabilities.evaluate(ProductFeature.motionSynthesis, edition).canConfigure, isFalse);
    final moonlight = ProductCapabilities.evaluate(ProductFeature.moonlight, edition);
    expect(moonlight.availability, ProductAvailability.limited);
    expect(moonlight.backend, 'harmony-native-gamestream');
    expect(moonlight.limits['uiMaxUhdFps'], 60);
    expect(moonlight.limits['physicalRumble'], isFalse);
    expect(moonlight.limits['physicalMotion'], isFalse);
  });

  test('HDR synthesis and source resolution follow the specific output implementation', () {
    final lg = ProductCapabilities.evaluate(
      ProductFeature.motionSynthesis,
      const ProductEdition(platform: 'webos', channel: 'lgStore'),
    );
    final samsung = ProductCapabilities.evaluate(
      ProductFeature.motionSynthesis,
      const ProductEdition(platform: 'tizen', channel: 'samsungStore'),
    );
    final desktop = ProductCapabilities.evaluate(
      ProductFeature.motionSynthesis,
      const ProductEdition(platform: 'linux', channel: 'direct'),
    );
    expect(lg.limits['sourceMaxWidth'], 4096);
    expect(lg.limits['hdrVectors'], isFalse);
    expect(samsung.limits['hdrSourceMaxWidth'], 3840);
    expect(samsung.limits['hdrBitDepth'], 10);
    expect(samsung.limits['hdrVectors'], isTrue);
    expect(samsung.limits['dolbyVisionVectors'], isFalse);
    expect(desktop.limits['sourceBitDepths'], [8, 10, 12, 16]);
    for (final result in [lg, samsung, desktop]) {
      expect(result.limits['neuralHdr'], isFalse);
      expect(result.runtime, ProductRuntimeAvailability.unknown);
      expect(result.toJson()['physicalQualification'], 'unknown');
    }
  });

  test('direct console pairing stays separate from the Roku gateway', () {
    for (final platform in ['roku', 'switch2', 'xboxSeriesS', 'xboxSeriesX']) {
      final edition = ProductEdition(platform: platform, channel: platform == 'roku' ? 'rokuStore' : 'direct');
      for (final feature in [ProductFeature.steamRemotePlay, ProductFeature.moonlight]) {
        final receiver = ProductCapabilities.evaluate(feature, edition);
        expect(receiver.availability, ProductAvailability.limited);
        expect(receiver.backend, platform == 'roku' ? 'jpeg-wav-gateway' : 'console-sdr-direct');
        expect(receiver.requirement, platform == 'roku' ? 'gateway' : 'receiver');
        if (platform != 'roku') {
          expect(receiver.limits['directMaxWidth'], 3840);
          expect(receiver.limits['directMaxUhdFps'], platform == 'switch2' ? 30 : 60);
          expect(receiver.limits['directMaxAudioChannels'], platform == 'switch2' ? 2 : 8);
          expect(receiver.limits['directHevc'], isTrue);
          expect(receiver.limits['gatewayControllers'], 1);
        }
        expect(receiver.limits['maxWidth'], platform == 'roku' ? 1280 : 4096);
        expect(receiver.limits['maxHeight'], platform == 'roku' ? 720 : 2160);
        expect(receiver.limits['controllers'], platform == 'roku' ? 1 : 4);
        expect(receiver.limits['hdr'], isFalse);
        expect(receiver.limits[platform == 'roku' ? 'maxFps' : 'jpegMaxHeight'], platform == 'roku' ? 20 : 720);
        expect(receiver.runtime, ProductRuntimeAvailability.unknown);
      }
    }
  });

  test('console reading, downloads and motion never imply native Dolby Vision', () {
    for (final platform in ['ps5', 'switch2', 'xboxSeriesS', 'xboxSeriesX']) {
      final edition = ProductEdition(platform: platform, channel: 'direct');
      for (final feature in [
        ProductFeature.independentLibraries,
        ProductFeature.downloads,
        ProductFeature.motionSynthesis,
      ]) {
        expect(ProductCapabilities.evaluate(feature, edition).availability, ProductAvailability.limited);
      }
      expect(ProductCapabilities.evaluate(ProductFeature.nativeDolbyVisionHdmi, edition).canConfigure, isFalse);
    }
  });

  test('a source-level native quality ceiling is not a runtime output claim', () {
    const edition = ProductEdition(platform: 'windows', channel: 'direct');
    final moonlight = ProductCapabilities.evaluate(ProductFeature.moonlight, edition);
    expect(moonlight.limits['requestMaxWidth'], 3840);
    expect(moonlight.runtime, ProductRuntimeAvailability.unknown);
    expect(moonlight.toJson()['physicalQualification'], 'unknown');
    expect(moonlight.toJson().containsKey('outputWidth'), isFalse);
  });

  test('local and unattended recording have different owners and requirements', () {
    const edition = ProductEdition(platform: 'androidTv', channel: 'googlePlay');
    final local = ProductCapabilities.evaluate(ProductFeature.localIptvRecording, edition);
    final server = ProductCapabilities.evaluate(ProductFeature.unattendedDvr, edition);
    expect(local.requirement, 'awakeDevice');
    expect(local.availability, ProductAvailability.limited);
    expect(server.backend, 'dispatcharr');
    expect(server.requirement, 'recordingServer');
  });

  test('console foreground capture and server schedules have distinct limits', () {
    for (final platform in ['switch2', 'xboxSeriesS', 'xboxSeriesX']) {
      final edition = ProductEdition(platform: platform, channel: 'direct');
      final local = ProductCapabilities.evaluate(ProductFeature.localIptvRecording, edition);
      final server = ProductCapabilities.evaluate(ProductFeature.unattendedDvr, edition);
      expect(local.requirement, 'awakeDevice');
      expect(local.limits['maxMiB'], 4095);
      expect(local.limits['timeShift'], isFalse);
      expect(server.backend, platform == 'switch2' ? 'jellyfin-dvr' : 'jellyfin-emby-dvr');
      expect(server.requirement, 'recordingServer');
      expect(server.runtime, ProductRuntimeAvailability.unknown);
    }
  });

  test('Web players use foreground clips and shared titles', () {
    for (final edition in const [
      ProductEdition(platform: 'browser', channel: 'web'),
      ProductEdition(platform: 'vega', channel: 'amazon'),
    ]) {
      final capture = ProductCapabilities.evaluate(ProductFeature.localIptvRecording, edition);
      expect(capture.requirement, 'awakeDevice');
      expect(capture.limits['maxMiB'], 32);
      expect(capture.limits['clearHlsTs'], isTrue);
      expect(capture.limits['maxStartDelayMinutes'], 1440);
      final podcasts = ProductCapabilities.evaluate(ProductFeature.podcastBackground, edition);
      if (edition.platform == 'browser') {
        expect(podcasts.backend, 'browser-periodic-sync');
        expect(podcasts.availability, ProductAvailability.limited);
        expect(podcasts.limits['maxShows'], 5);
        expect(podcasts.limits['sameOrigin'], isTrue);
      } else {
        expect(podcasts.canConfigure, isFalse);
      }
      expect(capture.limits['timeShift'], isFalse);
      final room = ProductCapabilities.evaluate(ProductFeature.watchTogether, edition);
      expect(room.backend, 'web-openwatchparty');
      expect(room.limits['maxDurationDifferenceMs'], 1500);
    }
  });

  test('Roku copies are bounded and evictable', () {
    const edition = ProductEdition(platform: 'roku', channel: 'rokuStore');
    final copies = ProductCapabilities.evaluate(ProductFeature.downloads, edition);
    expect(copies.backend, 'roku-cachefs');
    expect(copies.availability, ProductAvailability.limited);
    expect(copies.limits['persistent'], isFalse);
    expect(copies.limits['maxFileMiB'], 8);
    expect(copies.limits['totalMiB'], 16);
    expect(copies.limits['maxFiles'], 4);
    final recording = ProductCapabilities.evaluate(ProductFeature.localIptvRecording, edition);
    expect(recording.backend, 'roku-hls-clips');
    expect(recording.limits['maxMiB'], 8);
    expect(recording.limits['clearHlsTs'], isTrue);
    expect(recording.limits['maxStartDelayMinutes'], 1440);
    expect(recording.limits['timeShift'], isFalse);
  });

  test('Roku rooms require the native socket API and normal playback speed', () {
    const edition = ProductEdition(platform: 'roku', channel: 'rokuStore');
    final room = ProductCapabilities.evaluate(ProductFeature.watchTogether, edition);
    expect(room.backend, 'roku-openwatchparty');
    expect(room.availability, ProductAvailability.limited);
    expect(room.limits['minRokuOS'], 16);
    expect(room.limits['maxDurationDifferenceMs'], 1500);
    expect(room.limits['maxPlaybackRate'], 1);
  });

  test('Console rooms require matching seekable media', () {
    for (final platform in ['switch2', 'xboxSeriesS', 'xboxSeriesX']) {
      final edition = ProductEdition(platform: platform, channel: 'direct');
      final room = ProductCapabilities.evaluate(ProductFeature.watchTogether, edition);
      expect(room.backend, platform == 'switch2' ? 'switch2-openwatchparty' : 'xbox-openwatchparty');
      expect(room.availability, ProductAvailability.limited);
      expect(room.limits['maxDurationDifferenceMs'], 1500);
    }
  });

  test('unknown platforms fail closed and automotive restrictions preserve music', () {
    const unknown = ProductEdition(platform: 'unrecognized', channel: 'unknown');
    expect(ProductCapabilities.forEdition(unknown).every((capability) => !capability.canConfigure), isTrue);
    const car = ProductEdition(platform: 'android', channel: 'googlePlay', automotive: true);
    expect(ProductCapabilities.evaluate(ProductFeature.gameLibrary, car).canConfigure, isFalse);
    expect(ProductCapabilities.evaluate(ProductFeature.independentLibraries, car).canConfigure, isTrue);
  });

  test('diagnostics include edition and runtime facts without account data', () {
    const edition = ProductEdition(platform: 'webos', channel: 'lgStore');
    final report = ProductCapabilities.diagnostics(
      edition,
      runtime: {ProductFeature.moonlight: ProductRuntimeAvailability.ready},
    );
    expect(report['platform'], 'webos');
    expect(report['channel'], 'lgStore');
    final features = report['features'] as List;
    final moonlight = features.cast<Map<String, Object?>>().singleWhere((row) => row['feature'] == 'moonlight');
    expect(moonlight['runtime'], 'ready');
    expect(moonlight['physicalQualification'], 'unknown');
    expect(report.toString(), isNot(contains('accountId')));
    expect(report.toString(), isNot(contains('token')));
  });
}
