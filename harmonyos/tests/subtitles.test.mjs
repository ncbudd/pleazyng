// SPDX-License-Identifier: GPL-3.0-or-later
import assert from "node:assert/strict";
import test from "node:test";
import { parseSubtitles, subtitlesAt } from "../entry/src/main/ets/pages/SubtitleText.ts";

test("SubRip timing, overlapping cues, negative delay and backward seeks", () => {
  const cues = parseSubtitles("2\r\n00:00:02,100 --> 00:00:03,500\r\nSecond\r\n\r\n" +
    "1\r\n00:00:01,500 --> 00:00:04,000\r\n<i>First</i> &amp; last\r\n");
  assert.equal(subtitlesAt(cues, 2100, 0), "First & last\nSecond");
  assert.equal(subtitlesAt(cues, 3500, 0), "First & last");
  assert.equal(subtitlesAt(cues, 4000, 0), "");
  assert.equal(subtitlesAt(cues, 1000, -500), "First & last");
  assert.equal(subtitlesAt(cues, 2100, 1000), "");
  assert.equal(subtitlesAt(cues, 4100, 2000), "First & last\nSecond");
});

test("WebVTT keeps cue text, ignoring styles and notes", () => {
  const cues = parseSubtitles("\uFEFFWEBVTT\n\nNOTE metadata\n00:00.100 --> 00:02.000\nnot text\n\n" +
    "name\n00:01.123 --> 00:02.345 align:start\nHello <b>world</b>");
  assert.equal(subtitlesAt(cues,1123,0), "Hello world");
  assert.equal(cues.length,1);
});

test("SSA and ASS preserve commas and breaks, ignore drawings and comments", () => {
  const text = String.raw`[Script Info]
Title: ignored
[Events]
Format: Marked, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
Comment: Marked=0,0:00:01.25,0:00:03.00,Default,,0,0,0,,skip
Dialogue: Marked=0,0:00:01.25,0:00:03.00,Default,,0,0,0,,{\b1}One, two\Nthree\hfour
Dialogue: 0,0:00:01.25,0:00:03.00,Default,,0,0,0,,{\p1}m 0 0 l 100 50
[Fonts]
Dialogue: 0,0:00:01.25,0:00:03.00,Default,,0,0,0,,skip`;
  const cues=parseSubtitles(text);
  assert.equal(cues.length,1);
  assert.equal(subtitlesAt(cues,1249,0), "");
  assert.equal(subtitlesAt(cues,1250,0), "One, two\nthree four");
});

test("Malformed, binary, oversized and reversed intervals do not create cues", () => {
  for (const sample of ["", "[Events]\nDialogue: invalid", "00:60.000 --> 00:02.000\nbad",
    "00:03.000 --> 00:02.000\nbad", "00:00.000 --> 00:02.000\n\0", "x".repeat(2097153)])
    assert.throws(() => parseSubtitles(sample));
});
