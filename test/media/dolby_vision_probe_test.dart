import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/dolby_vision_probe.dart';

List<int> word(int value) => (ByteData(4)..setUint32(0, value)).buffer.asUint8List();
List<int> atom(String id, List<int> bytes) => [...word(bytes.length + 8), ...id.codeUnits, ...bytes];
List<int> record(int profile, int id) => [
  1,
  0,
  profile << 1,
  48 | (profile == 7 ? 7 : 5),
  id << 4,
  ...List.filled(19, 0),
];
List<int> track(int id, {int profile = 8, List<int> tables = const []}) {
  final config = atom(profile == 7 ? 'dvcC' : 'dvvC', record(profile, id));
  final sample = atom('hvc1', [...List.filled(78, 0), ...config]);
  final stsd = atom('stsd', [...word(0), ...word(1), ...sample]);
  return atom(
    'trak',
    atom('mdia', [
      ...atom('hdlr', [...word(0), ...word(0), ...'vide'.codeUnits]),
      ...atom('minf', atom('stbl', [...tables, ...stsd])),
    ]),
  );
}

List<int> element(List<int> tag, List<int> data) => [
  ...tag,
  if (data.length < 127)
    128 + data.length
  else ...[
    0x20 | data.length >> 16,
    data.length >> 8 & 255,
    data.length & 255,
  ],
  ...data,
];

void main() {
  test('reads only complete single-track MP4 configurations', () {
    for (final id in [1, 2, 4]) {
      final data = Uint8List.fromList(atom('moov', track(id)));
      final video = parseDolbyVisionHeader(data);
      expect(video?.doviCompatibilityId, id);
      expect(video?.doviProfile, 8);
      expect(video?.doviLevel, 6);
      expect(video?.doviEnhancementLayerPresent, false);
      for (var i = 0; i < data.length; i++) {
        expect(parseDolbyVisionHeader(Uint8List.sublistView(data, 0, i)), null);
      }
    }
    expect(parseDolbyVisionHeader(Uint8List.fromList(atom('moov', [...track(1), ...track(4)]))), null);
    expect(parseDolbyVisionHeader(Uint8List.fromList(atom('mdat', track(1)))), null);
  });
  test('skips payload to a tail moov without reading the movie', () async {
    final dir = await Directory.systemTemp.createTemp('probe');
    try {
      final file = File('${dir.path}/video.mp4');
      await file.writeAsBytes([
        ...atom('ftyp', 'isom'.codeUnits),
        ...atom('mdat', List.filled(1200000, 0)),
        ...atom('moov', track(4)),
      ]);
      expect((await localDolbyVision(file.uri))?.doviCompatibilityId, 4);
      expect(await localDolbyVision(Uri.parse('https://invalid.test/file.mp4')), null);
    } finally {
      await dir.delete(recursive: true);
    }
  });
  test('large movie indexes preserve the selected layer and expose late conflicting tracks', () async {
    final dir = await Directory.systemTemp.createTemp('probe-index');
    try {
      final file = File('${dir.path}/large.mp4');
      final table = atom('stsz', [...word(0), ...word(0), ...word(270000), ...Uint8List(1080000)]);
      for (final (profile, id) in [(7, 6), (8, 1), (8, 2), (8, 4)]) {
        final body = track(id, profile: profile, tables: table);
        await file.writeAsBytes([...word(1), ...'moov'.codeUnits, ...word(0), ...word(body.length + 16), ...body]);
        final criteria = await localDolbyVision(file.uri);
        expect(criteria?.doviProfile, profile);
        expect(criteria?.doviCompatibilityId, id);
        expect(criteria?.doviEnhancementLayerPresent, profile == 7);
      }
      final first = track(6, profile: 7);
      await file.writeAsBytes(atom('moov', [...first, ...atom('free', table), ...track(4)]));
      expect(await localDolbyVision(file.uri), isNull);
      await file.writeAsBytes(atom('moov', [...first, ...atom('free', table), ...word(128), ...'trak'.codeUnits]));
      expect(await localDolbyVision(file.uri), isNull);
      await file.writeAsBytes([...word(0), ...'moov'.codeUnits, ...first]);
      expect((await localDolbyVision(file.uri))?.doviProfile, 7);
    } finally {
      await dir.delete(recursive: true);
    }
  });
  test('Matroska reads a mapped RPU record in an unknown-length segment', () {
    final mapping = element(
      [0x41, 0xe4],
      [
        ...element([0x41, 0xe7], 'dvcC'.codeUnits),
        ...element([0x41, 0xed], record(7, 6)),
      ],
    );
    final stream = element(
      [0xae],
      [
        ...element([0x83], [0, 1]),
        ...element([0x86], 'V_MPEGH/ISO/HEVC'.codeUnits),
        ...mapping,
      ],
    );
    final data = Uint8List.fromList([
      0x1a,
      0x45,
      0xdf,
      0xa3,
      0x80,
      0x18,
      0x53,
      0x80,
      0x67,
      0xff,
      ...element([0x16, 0x54, 0xae, 0x6b], stream),
    ]);
    final video = parseDolbyVisionHeader(data);
    expect(video?.doviProfile, 7);
    expect(video?.doviEnhancementLayerPresent, true);
    expect(video?.doviCompatibilityId, 6);
    data[10] = 0;
    expect(parseDolbyVisionHeader(data), null);
  });
  test('Matroska skips large elements and treats every open segment size as unknown', () async {
    final dir = await Directory.systemTemp.createTemp('mkv-probe');
    try {
      final file = File('${dir.path}/late-tracks.mkv');
      const root = [0x1a, 0x45, 0xdf, 0xa3, 0x80, 0x18, 0x53, 0x80, 0x67];
      const tracks = [0x16, 0x54, 0xae, 0x6b];
      final stream = element(
        [0xae],
        [
          ...element([0x83], [1]),
          ...element([0x86], 'V_MPEGH/ISO/HEVC'.codeUnits),
          ...element(
            [0x41, 0xe4],
            [
              ...element([0x41, 0xe7], 'dvvC'.codeUnits),
              ...element([0x41, 0xed], record(8, 4)),
            ],
          ),
        ],
      );
      for (var width = 1; width <= 8; width++) {
        final header = [...root, 255 >> (width - 1), ...List.filled(width - 1, 255)];
        final data = Uint8List.fromList([
          ...header,
          ...element([0xec], Uint8List(160)),
          ...element(tracks, stream),
        ]);
        expect(parseDolbyVisionHeader(data)?.doviCompatibilityId, 4);
        await file.writeAsBytes(data);
        expect((await localDolbyVision(file.uri))?.doviCompatibilityId, 4);
      }
      Future<void> afterPadding(List<int> tail) async {
        final output = await file.open(mode: FileMode.write);
        try {
          // Void with a 3-byte VINT and 1 MiB of padding.
          await output.writeFrom([...root, 0xff, 0xec, 0x30, 0, 0]);
          await output.setPosition(await output.position() + 0x100000);
          await output.writeFrom(tail);
        } finally {
          await output.close();
        }
      }

      await afterPadding(element(tracks, stream));
      expect((await localDolbyVision(file.uri))?.doviProfile, 8);
      for (final tail in [
        element(tracks, [...stream, ...stream]),
        [...tracks, 0xff, ...stream],
        [...tracks, 0x40],
        [...tracks, 128 + stream.length + 1, ...stream],
        element([0xec], element(tracks, stream)),
      ]) {
        await afterPadding(tail);
        expect(await localDolbyVision(file.uri), isNull);
      }
    } finally {
      await dir.delete(recursive: true);
    }
  });
  test('stale track or mapped PQ cannot relabel a Profile 8 HLG base', () async {
    final values = {
      'current-tracks/video/id': '1',
      'current-tracks/video/dolby-vision-profile': '8',
      'video-dec-params/colormatrix': 'dolbyvision',
      'video-dec-params/gamma': 'pq',
      'video-dec-params/primaries': 'bt.2020',
    };
    expect(await probeSelectedDolbyVision((key) async => values[key]), null);
    values['video-dec-params/colormatrix'] = 'bt.2020-ncl';
    values['video-dec-params/gamma'] = 'hlg';
    expect((await probeSelectedDolbyVision((key) async => values[key]))?.transfer, 'hlg');
    expect(
      await probeSelectedDolbyVision((key) async {
        if (key.endsWith('gamma')) values['current-tracks/video/id'] = '2';
        return values[key];
      }),
      null,
    );
  });
}
