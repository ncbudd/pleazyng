import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/core/media/ng_format.dart';
import 'package:plezy/ng/core/detail/ng_play_rule.dart';
import 'package:plezy/ng/core/detail/ng_versions.dart';

import 'detail_fixtures.dart';

NgVersionOption _option(String id, int height, {int index = 0, bool stereo = false}) {
  final version = boardVersion(id: id, height: height, videoCodec: 'hevc', audioCodec: 'eac3', channels: 6);
  final item = boardMovie(id: id, title: 'Avatar', year: 2009, library: 'Movies', version: version);
  return NgVersionOption(
    copy: item,
    mediaIndex: index,
    version: version,
    format: NgCopyFormat.of(version, libraryTitle: 'Movies'),
    stereo3d: stereo,
  );
}

void main() {
  final k4 = _option('a', 2160);
  final hd = _option('b', 1080);
  final threeD = _option('c', 1080, stereo: true);
  final options = [k4, hd, threeD];

  group('NgPlayRule', () {
    test('encodes and decodes', () {
      expect(NgPlayRule.decode(NgPlayRule.best.encoded), NgPlayRule.best);
      expect(NgPlayRule.decode(NgPlayRule.last.encoded), NgPlayRule.last);
      expect(NgPlayRule.decode(const NgPlayRule.always('4K').encoded), const NgPlayRule.always('4K'));
      expect(NgPlayRule.decode('nonsense'), NgPlayRule.best);
      expect(NgPlayRule.decode(null), NgPlayRule.best);
    });

    test('choices are one per resolution and never 3D', () {
      final choices = ngPlayRuleChoices(options);
      expect(choices.map(ngPlayRuleToken).toList(), ['4K', '1080p']);
    });

    test('best starts on the first non-3D copy', () {
      expect(ngStartOptionFor(options)?.key, k4.key);
      expect(ngStartOptionFor([threeD, hd])?.key, hd.key);
    });

    test('always starts on the matching resolution, else the best copy', () {
      expect(ngStartOptionFor(options, rule: const NgPlayRule.always('1080p'))?.key, hd.key);
      expect(ngStartOptionFor(options, rule: const NgPlayRule.always('720p'))?.key, k4.key);
    });

    test('always never picks a 3D copy', () {
      expect(ngOptionForRule([threeD], const NgPlayRule.always('1080p')), isNull);
    });

    test('last starts on the copy played last', () {
      expect(ngStartOptionFor(options, rule: NgPlayRule.last, lastKey: hd.key)?.key, hd.key);
      expect(ngStartOptionFor(options, rule: NgPlayRule.last)?.key, k4.key);
    });

    test('the title key is stable and non-empty', () {
      expect(ngPlayRuleKey(k4.copy), ngPlayRuleKey(hd.copy));
      expect(ngPlayRuleKey(k4.copy), isNotEmpty);
    });
  });
}
