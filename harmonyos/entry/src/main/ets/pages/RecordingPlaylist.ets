// SPDX-License-Identifier: GPL-3.0-or-later
export interface RecordingSegment {
  address: string;
  milliseconds: number;
}

export interface RecordingList {
  next: number;
  ended: boolean;
  refresh: number;
  segments: RecordingSegment[];
}

// A capture never follows a master playlist, a key, a discontinuity or a
// cross-site segment. Validate even the part before the chosen live edge.
export function recordingList(address: string, text: string, next: number): RecordingList {
  const slash = address.indexOf('/', 8);
  const origin = address.slice(0, slash);
  const base = address.slice(0, address.lastIndexOf('/') + 1);
  const lines = text.split(/\r?\n/);
  if (slash < 0 || !/^https:\/\/[a-zA-Z0-9.-]+(:[0-9]{1,5})?$/i.test(origin) ||
    lines.shift() !== '#EXTM3U' || text.includes('\x00')) throw new Error('Invalid HLS header');
  let sequence = -1;
  let target = 0;
  let duration = 0;
  let ended = false;
  const rows: RecordingSegment[] = [];
  for (const line of lines) {
    if (!line.length) continue;
    if (ended || line.includes('\r')) throw new Error('Invalid HLS line');
    if (/^#EXT-X-MEDIA-SEQUENCE:\d+$/.test(line)) {
      if (sequence >= 0 || rows.length || duration) throw new Error('Unexpected sequence');
      sequence = Number(line.slice(22));
    } else if (/^#EXT-X-TARGETDURATION:\d+$/.test(line)) {
      if (target) throw new Error('Duplicate target');
      target = Number(line.slice(22));
      if (!target || target > 60) throw new Error('Invalid HLS target');
    } else if (/^#EXTINF:\d+(\.\d+)?,/.test(line)) {
      if (duration) throw new Error('Missing segment');
      // Parse decimal digits directly so exact milliseconds stay exact.
      const parts = line.slice(8, line.indexOf(',')).split('.');
      const fraction = parts[1] || '';
      duration = Number(parts[0]) * 1000 + Number((fraction + '000').slice(0, 3));
      if (/[1-9]/.test(fraction.slice(3))) duration++;
      if (!duration || duration > 60000) throw new Error('Invalid segment duration');
    } else if (line === '#EXT-X-ENDLIST') {
      ended = true;
    } else if (/^#EXT-X-(VERSION:\d+|INDEPENDENT-SEGMENTS|PROGRAM-DATE-TIME:.+|PLAYLIST-TYPE:(VOD|EVENT))$/.test(line)) {
      continue;
    } else if (line.startsWith('#EXT')) {
      throw new Error('Unsupported HLS directive');
    } else if (!line.startsWith('#')) {
      const path = line.startsWith(origin + '/') ? line.slice(origin.length) : line;
      if (!duration || rows.length >= 2048 || !/^\/?[a-zA-Z0-9._~-][a-zA-Z0-9._~/-]*\.ts$/i.test(path) ||
        /(^|\/)\.\.?\//.test(path)) throw new Error('Invalid segment');
      const url = (path.startsWith('/') ? origin : base) + path;
      if (url.length > 1800) throw new Error('Oversized URL');
      rows.push({ address: url, milliseconds: duration });
      duration = 0;
    }
  }
  if (sequence < 0) sequence = 0;
  if (duration || !rows.length || !target || !Number.isSafeInteger(sequence + rows.length)) {
    throw new Error('Incomplete playlist');
  }
  const start = next < 0 ? (ended ? 0 : Math.max(0, rows.length - 3)) : next - sequence;
  if (start < 0 || start > rows.length) throw new Error('Live playlist skipped or reset');
  return { next: sequence + rows.length, ended: ended, refresh: Math.min(10000, target * 500), segments: rows.slice(start) };
}
