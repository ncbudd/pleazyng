// SPDX-License-Identifier: GPL-3.0-or-later

// One continuous, clear MPEG-TS rendition. Validate the whole response before
// fetching children, including segments skipped at the live edge.
function segmentUrl(line, base) {
  if (line.startsWith("//") || /[^\x21-\x7e]|[\\@?#%]|(?:^|\/)\.\.\//.test(line) ||
      !/\.ts$/i.test(line) || (line.includes(":") && !line.startsWith("https://")))
    throw new Error("Invalid segment path");
  const url = new URL(line, base);
  if (url.origin !== base.origin || url.href.length >= 4096) throw new Error("Invalid segment origin");
  return url.href;
}

export function mediaPlaylist(text, base, next) {
  const lines = text.split(/\r?\n/);
  if (lines.shift() !== "#EXTM3U" || text.includes("\0")) throw new Error("Missing playlist header");
  let sequence, target, ended = false, duration;
  const segments = [];
  for (const line of lines) {
    if (!line) continue;
    if (ended || line.includes("\r")) throw new Error("Invalid playlist line");
    if (/^#EXT-X-MEDIA-SEQUENCE:\d+$/.test(line)) {
      if (sequence !== undefined || duration || segments.length) throw new Error("Unexpected sequence");
      sequence = Number(line.split(":")[1]);
    } else if (/^#EXT-X-TARGETDURATION:\d+$/.test(line)) {
      if (target) throw new Error("Duplicate target");
      target = Number(line.split(":")[1]);
      if (!target || target > 60) throw new Error("Invalid target");
    } else if (/^#EXTINF:\d+(\.\d+)?,/.test(line)) {
      if (duration) throw new Error("Missing segment");
      // Parse decimal digits directly so exact milliseconds stay exact.
      const parts = line.slice(8, line.indexOf(',')).split('.');
      const fraction = parts[1] || '';
      duration = Number(parts[0]) * 1000 + Number((fraction + '000').slice(0, 3));
      if (/[1-9]/.test(fraction.slice(3))) duration++;
      if (!duration || duration > 60000) throw new Error("Invalid duration");
    } else if (line === "#EXT-X-ENDLIST") ended = true;
    else if (/^#EXT-X-(VERSION:\d+|PROGRAM-DATE-TIME:.+|PLAYLIST-TYPE:(VOD|EVENT)|INDEPENDENT-SEGMENTS)$/.test(line)) continue;
    else if (line.startsWith("#EXT")) throw new Error("Unsupported HLS feature");
    else if (!line.startsWith("#")) {
      if (!duration || segments.length >= 2048) throw new Error("Invalid segment");
      segments.push({duration, url:segmentUrl(line, base)});
      duration = undefined;
    }
  }
  sequence ??= 0;
  if (!segments.length || duration || !target || !Number.isSafeInteger(sequence + segments.length))
    throw new Error("Incomplete playlist");
  const first = next === undefined ? (ended ? 0 : Math.max(0, segments.length-3)) : next - sequence;
  if (first < 0 || first > segments.length) throw new Error("Playlist skipped or reset");
  return {segments:segments.slice(first), next:sequence + segments.length, ended, target};
}
