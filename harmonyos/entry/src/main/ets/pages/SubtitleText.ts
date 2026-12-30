// SPDX-License-Identifier: GPL-3.0-or-later
// Shared by the HarmonyOS player and the browser and Vega bundles.
// Times are seconds. Style commands and drawing instructions are never rendered.
export class SubtitleCue {
  begin: number;
  end: number;
  body: string;
  latest: number = 0;
  constructor(begin: number, end: number, body: string) {
    this.begin = begin;
    this.end = end;
    this.body = body;
  }
}

function seconds(value: string): number {
  const fields = value.replace(',', '.').split(':');
  const hours = fields.length === 3 ? Number(fields[0]) : 0;
  const minutes = Number(fields[fields.length - 2]);
  const secs = Number(fields[fields.length - 1]);
  return minutes < 60 && secs < 60 ? hours * 3600 + minutes * 60 + secs : NaN;
}

function add(cues: SubtitleCue[], start: string, stop: string, body: string): void {
  const a = seconds(start);
  const b = seconds(stop);
  if (a < b && b <= 604800 && body.length > 0 && body.length <= 4096) {
    if (cues.length >= 20000) throw new Error('Too many captions');
    cues.push(new SubtitleCue(a, b, body));
  }
}

function dialogue(cues: SubtitleCue[], lines: string[]): void {
  let events = false;
  let fields = ['layer', 'start', 'end', 'style', 'name', 'marginl', 'marginr', 'marginv', 'effect', 'text'];
  const timestamp = /^\d{1,3}:\d{2}:\d{2}\.\d{2,3}$/;
  for (const raw of lines) {
    const line = raw.trim();
    if (line.startsWith('[')) {
      events = line.toLowerCase() === '[events]';
      continue;
    }
    if (!events || line.length > 8192) continue;
    if (/^format:/i.test(line)) {
      fields = line.slice(7).toLowerCase().split(',').map((s: string) => s.trim());
      continue;
    }
    if (!/^dialogue:/i.test(line) || fields.length > 32 || fields[fields.length - 1] !== 'text') continue;
    const parts = line.slice(9).split(',');
    const start = parts[fields.indexOf('start')]?.trim() || '';
    const stop = parts[fields.indexOf('end')]?.trim() || '';
    if (!timestamp.test(start) || !timestamp.test(stop)) continue;
    const rawBody = parts.slice(fields.length - 1).join(',');
    if (/\{[^{}]*\\p\s*[1-9]/i.test(rawBody)) continue;
    const body = rawBody.replace(/\{[^{}]*\}/g, '').replace(/\\[Nn]/g, '\n').replace(/\\h/g, ' ').trim();
    add(cues, start, stop, body);
  }
}

export function parseSubtitles(input: string): SubtitleCue[] {
  const cues: SubtitleCue[] = [];
  if (input.length > 2097152 || input.includes('\0')) throw new Error('Invalid file');
  const text = input.replace(/^\uFEFF/, '').replace(/\r\n?/g, '\n');
  if (/^[ \t]*\[events\][ \t]*$/im.test(text)) {
    dialogue(cues, text.split('\n'));
  } else {
    const timing = /^((?:\d{1,3}:)?\d{2}:\d{2}[.,]\d{3})[ \t]+-->[ \t]+((?:\d{1,3}:)?\d{2}:\d{2}[.,]\d{3})(?:[ \t].*)?$/;
    for (const block of text.split(/\n[ \t]*\n/)) {
      const lines = block.trim().split('\n');
      if (/^(WEBVTT|NOTE|STYLE|REGION)(?:\s|$)/.test(lines[0])) continue;
      if (!lines[0].includes('-->')) lines.shift();
      const match = timing.exec(lines.shift() || '');
      if (!match) continue;
      const body = lines.join('\n').replace(/<[^>\n]{1,256}>/g, '').replace(/&lt;/g, '<')
        .replace(/&gt;/g, '>').replace(/&amp;/g, '&').trim();
      add(cues, match[1], match[2], body);
    }
  }
  if (!cues.length) throw new Error('No captions');
  cues.sort((a: SubtitleCue, b: SubtitleCue) => a.begin - b.begin);
  let latest = 0;
  for (const cue of cues) {
    latest = Math.max(latest, cue.end);
    cue.latest = latest;
  }
  return cues;
}

// Locate cues independently of the last callback so backwards seeks and
// overlapping lines work without replaying a file from the beginning.
export function subtitlesAt(cues: SubtitleCue[], ms: number, delayMs: number): string {
  const time = (ms - delayMs) / 1000;
  let first = 0;
  let last = cues.length;
  while (first < last) {
    const mid = Math.floor((first + last) / 2);
    if (cues[mid].begin <= time) first = mid + 1;
    else last = mid;
  }
  const visible: string[] = [];
  for (let i = first - 1; i >= 0 && cues[i].latest > time && visible.length < 3; i--) {
    if (time < cues[i].end) visible.unshift(cues[i].body);
  }
  return visible.join('\n');
}
