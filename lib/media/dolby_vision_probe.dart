import 'dart:io';
import 'dart:typed_data';

import 'media_display_criteria.dart';

const _limit = 1024 * 1024;
const _dvcC = 0x64766343, _dvvC = 0x64767643;
const _moov = 0x6d6f6f76, _trak = 0x7472616b, _mdia = 0x6d646961, _hdlr = 0x68646c72;
const _minf = 0x6d696e66, _stbl = 0x7374626c, _stsd = 0x73747364;
typedef _Element = ({int id, int start, int end});

/// Probe a local file only. Skip the mdat rather than reading the movie to
/// reach a tail moov. Truncated or ambiguous headers defer to the demuxer.
Future<MediaDisplayCriteria?> localDolbyVision(Uri uri) async {
  if (uri.scheme != 'file' || uri.host.isNotEmpty) return null;
  RandomAccessFile? file;
  try {
    final local = File.fromUri(uri);
    if (await FileSystemEntity.type(local.path) != FileSystemEntityType.file) return null;
    file = await local.open();
    final size = await file.length();
    var offset = 0;
    for (var count = 0; count < 32 && offset + 8 <= size; count++) {
      await file.setPosition(offset);
      final header = await file.read(16);
      if (header.length < 8) return null;
      final h = ByteData.sublistView(header);
      final type = h.getUint32(4);
      final mkv = offset == 0 && h.getUint32(0) == 0x1a45dfa3;
      if (mkv) {
        await file.setPosition(0);
        return parseDolbyVisionHeader(await file.read(size.clamp(0, _limit)));
      }
      final short = h.getUint32(0);
      final prefix = short == 1 ? 16 : 8;
      if (header.length < prefix) return null;
      final length = switch (short) {
        0 => size - offset,
        1 => h.getUint64(8),
        _ => short,
      };
      if (length < prefix || length > size - offset) return null;
      if (type == _moov) {
        if (length > _limit || short == 0) {
          return parseDolbyVisionHeader(await _movieMetadata(file, offset + prefix, offset + length));
        }
        await file.setPosition(offset);
        return parseDolbyVisionHeader(await file.read(length));
      }
      offset += length;
    }
  } on Object {
    return null;
  } finally {
    try {
      await file?.close();
    } on FileSystemException {
      /* optional metadata */
    }
  }
  return null;
}

/// A feature-length MP4 can have megabytes of timestamps and byte offsets.
/// Keep only the structural path to each handler and sample description.
/// Reuse the same record parser and account for every track, including tracks
/// after very large tables. Depth is bounded by the allowed parent/child pairs.
Future<Uint8List> _movieMetadata(RandomAccessFile file, int start, int end) async {
  const keep = {
    _moov: {_trak},
    _trak: {_mdia},
    _mdia: {_hdlr, _minf},
    _minf: {_stbl},
    _stbl: {_stsd},
  };
  final bytes = Uint8List(_limit);
  final output = ByteData.sublistView(bytes);
  var written = 0;
  var budget = _limit;
  var boxes = 4096;

  Future<Uint8List> read(int offset, int length) async {
    if (length > budget) throw const FormatException();
    budget -= length;
    await file.setPosition(offset);
    final data = await file.read(length);
    if (data.length != length) throw const FormatException();
    return data;
  }

  Future<void> copyBox(int id, int pos, int limit) async {
    final base = written;
    written += 8;
    final children = keep[id];
    if (children == null) {
      final length = limit - pos;
      if (length > bytes.length - written) throw const FormatException();
      bytes.setRange(written, written + length, await read(pos, length));
      written += length;
    } else {
      while (pos < limit) {
        if (--boxes < 0 || limit - pos < 8) throw const FormatException();
        final header = ByteData.sublistView(await read(pos, 8));
        final short = header.getUint32(0);
        final child = header.getUint32(4);
        final prefix = short == 1 ? 16 : 8;
        if (limit - pos < prefix) throw const FormatException();
        final length = short == 1 ? ByteData.sublistView(await read(pos + 8, 8)).getUint64(0) : short;
        if (length < prefix || length > limit - pos) throw const FormatException();
        if (children.contains(child)) await copyBox(child, pos + prefix, pos + length);
        pos += length;
      }
    }
    output.setUint32(base, written - base);
    output.setUint32(base + 4, id);
  }

  await copyBox(_moov, start, end);
  return Uint8List.sublistView(bytes, 0, written);
}

/// Read structured configuration records, never filenames or arbitrary
/// matches in compressed payloads. Decline files with several video tracks.
MediaDisplayCriteria? parseDolbyVisionHeader(Uint8List bytes) {
  if (bytes.length < 8 || bytes.length > _limit) return null;
  final b = ByteData.sublistView(bytes);
  final mkv = b.getUint32(0) == 0x1a45dfa3;
  var budget = 4096;
  var videos = 0;
  final records = <_Element>[];

  Iterable<_Element> children(int pos, int end) sync* {
    int vint(bool id) {
      int first = b.getUint8(pos++), mask = 128, width = 1;
      while ((first & mask) == 0) {
        if (++width > (id ? 4 : 8)) throw const FormatException();
        mask >>= 1;
      }
      var value = id ? first : first & (mask - 1);
      for (var i = 1; i < width; i++) {
        value = (value << 8) | b.getUint8(pos++);
      }
      return value;
    }

    while (pos < end) {
      if (--budget < 0) throw const FormatException();
      final int id, length;
      if (mkv) {
        id = vint(true);
        length = vint(false);
      } else {
        final size = b.getUint32(pos);
        id = b.getUint32(pos + 4);
        final header = size == 1 ? 16 : 8;
        length = (size == 1 ? b.getUint64(pos + 8) : size) - header;
        pos += header;
      }
      if (length < 0 || pos > end) throw const FormatException();
      final remaining = end - pos;
      // The outer Segment can extend beyond the probe. Only complete
      // track lists are eligible, even for a million-byte metadata block.
      if (length > remaining && !(mkv && id == 0x18538067)) throw const FormatException();
      final next = pos + (length > remaining ? remaining : length);
      yield (id: id, start: pos, end: next);
      pos = next;
    }
  }

  try {
    if (mkv) {
      final segment = children(0, bytes.length).firstWhere((e) => e.id == 0x18538067);
      final tracks = children(segment.start, segment.end).firstWhere((e) => e.id == 0x1654ae6b);
      for (final track in children(tracks.start, tracks.end).where((e) => e.id == 0xae)) {
        final fields = children(track.start, track.end).toList();
        final type = fields.singleWhere((e) => e.id == 0x83);
        if (type.end <= type.start || type.end - type.start > 8) return null;
        if (bytes[type.end - 1] != 1 || bytes.getRange(type.start, type.end - 1).any((v) => v != 0)) continue;
        videos++;
        final codec = fields.singleWhere((e) => e.id == 0x86);
        if (String.fromCharCodes(bytes, codec.start, codec.end) != 'V_MPEGH/ISO/HEVC') continue;
        if (fields.any((e) => e.id == 0x6d80)) return null;
        for (final mapping in fields.where((e) => e.id == 0x41e4)) {
          final props = children(mapping.start, mapping.end).toList();
          final name = props.singleWhere((e) => e.id == 0x41e7);
          if (name.end - name.start == 4 && const {_dvcC, _dvvC}.contains(b.getUint32(name.start))) {
            records.add(props.singleWhere((e) => e.id == 0x41ed));
          }
        }
      }
    } else {
      final moov = children(0, bytes.length).singleWhere((e) => e.id == _moov);
      for (final track in children(moov.start, moov.end).where((e) => e.id == _trak)) {
        final mdia = children(track.start, track.end).singleWhere((e) => e.id == _mdia);
        final handler = children(mdia.start, mdia.end).singleWhere((e) => e.id == _hdlr);
        if (handler.end - handler.start < 12) return null;
        if (b.getUint32(handler.start + 8) != 0x76696465) continue;
        videos++;
        var parent = mdia;
        for (final id in [_minf, _stbl, _stsd]) {
          parent = children(parent.start, parent.end).singleWhere((e) => e.id == id);
        }
        if (parent.end - parent.start < 8 || b.getUint32(parent.start + 4) != 1) return null;
        final sample = children(parent.start + 8, parent.end).single;
        if (!const {0x68657631, 0x68766331, 0x64766831, 0x64766865}.contains(sample.id)) return null;
        records.addAll(children(sample.start + 78, sample.end).where((e) => e.id == _dvcC || e.id == _dvvC));
      }
    }
    if (videos != 1 || records.length != 1) return null;
    final record = records.single;
    final i = record.start;
    if (record.end - i != 24 || bytes[i] != 1) return null;
    final profile = bytes[i + 2] >> 1;
    final flags = bytes[i + 3];
    final id = bytes[i + 4] >> 4;
    if (profile != 7 && profile != 8 && profile != 5) return null;
    return MediaDisplayCriteria(
      doviProfile: profile,
      doviLevel: ((bytes[i + 2] & 1) << 5) | (flags >> 3),
      doviCompatibilityId: id,
      doviBaseLayerPresent: flags & 1 != 0,
      doviEnhancementLayerPresent: flags & 2 != 0,
      doviRpuPresent: flags & 4 != 0,
    );
  } on FormatException {
    return null;
  } on RangeError {
    return null;
  } on StateError {
    return null;
  }
}

/// A demuxed P7 profile identifies the disc HDR10 base. Profile 8 needs
/// specific transfer and primaries from the same decoded track.
Future<MediaDisplayCriteria?> probeSelectedDolbyVision(Future<String?> Function(String) read) async {
  try {
    final track = await read('current-tracks/video/id');
    if (track == null || track.isEmpty) return null;
    final profile = int.tryParse(await read('current-tracks/video/dolby-vision-profile') ?? '');
    if (profile != 7 && profile != 8) return null;
    // A mapped Dolby picture exposes PQ even if the original base was
    // HLG. Only infer Profile 8 from an ordinary YCbCr representation.
    final matrix = await read('video-dec-params/colormatrix');
    if (profile == 8 && !const {'bt.2020-ncl', 'bt.709', 'bt.2020-nc'}.contains(matrix)) return null;
    final transfer = await read('video-dec-params/gamma');
    final primaries = await read('video-dec-params/primaries');
    if (track != await read('current-tracks/video/id')) return null;
    return MediaDisplayCriteria(
      doviProfile: profile,
      doviCompatibilityId: profile == 7 ? 6 : null,
      transfer: transfer,
      primaries: primaries,
    );
  } on Object {
    return null;
  }
}
