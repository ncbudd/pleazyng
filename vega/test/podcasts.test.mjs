// SPDX-License-Identifier: GPL-3.0-or-later
import test from "node:test";
import assert from "node:assert/strict";
import { episode } from "../web/podcasts.js";
import { fetchFile } from "../web/offline.js";

const feed = {kind:"feed", name:"Local news", url:"https://pod.example/shows/rss.xml"};
const valid = {type:"audio/mpeg", length:"3", name:"Daily", url:"episode.mp3"};

test("Only bounded same-origin audio files can be scheduled", () => {
  assert.deepEqual(episode(feed, valid), {url:"https://pod.example/shows/episode.mp3", name:"Daily",
    kind:"media", favorite:false, bytes:3});
  for (const url of ["http://pod.example/episode.mp3", "../sample.m3u8", "//cdn.example/show.mp3",
    "https://person:pw@pod.example/show.mp3", "private.mp3?k=hidden", "/private.mp3#secret", "data:audio/mp3,"]) {
    assert.equal(episode(feed, {...valid, url}), null);
  }
  for (const length of ["0", null, "-2", "1e3", "67108865", "3mb", undefined])
    assert.equal(episode(feed, {...valid, length}), null);
  assert.equal(episode(feed, {...valid, type:"video/mp4"}), null);
});

test("Scheduled downloads reject mismatched or unknown lengths before committing", async t => {
  const row = episode(feed, valid);
  const fetch = t.mock.method(globalThis, "fetch", async () => new Response("abc"));
  for (const [length, body] of [[undefined,"abc"], ["4","abcd"], ["3","ab"], ["3","abcd"]]) {
    fetch.mock.mockImplementation(async () => new Response(body, {headers:{"Content-Type":"audio/mpeg",
      ...(length && {"Content-Length":length})}}));
    await assert.rejects(fetchFile(row, new AbortController().signal, () => {}, row.bytes));
  }
  fetch.mock.mockImplementation(async () => new Response("abc", {headers:{"Content-Type":"audio/mpeg","Content-Length":"3"}}));
  assert.equal((await fetchFile(row, new AbortController().signal, () => {}, row.bytes)).size, 3);
});
