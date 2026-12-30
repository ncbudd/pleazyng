import assert from "node:assert/strict";
import test from "node:test";
import { browse, decodeSources, parseItems, source } from "../web/sources.js";

const list = {name:"Radio", kind:"playlist", url:"https://radio.example/streams/list.m3u"};
test("Explicit library saves are named, validated, bounded and unique", () => {
  assert.deepEqual(decodeSources(null), []);
  assert.deepEqual(decodeSources(JSON.stringify([{...list, favorite:true, password:"ignore"}])), [{...list, favorite:true}]);
  for (const url of ["javascript:alert(1)", "http://unsafe.example", "https://user:pw@radio.example/", list.url + "#secret"]) {
    assert.throws(() => source({...list, url}));
  }
  assert.throws(() => decodeSources(JSON.stringify([{...list, url:list.url + "?api_key=secret"}])));
  assert.throws(() => decodeSources(JSON.stringify([list, list])));
  assert.throws(() => decodeSources("not JSON"));
  assert.throws(() => decodeSources(JSON.stringify(Array.from({length:51}, (_, i) => ({...list,url:list.url+i})))));
});
test("M3U resolves relative streams and avoids mixed content, URL labels and HLS segments", () => {
  assert.deepEqual(parseItems(list, "#EXTM3U\r\n#EXTINF:-1,News\nlive.mp3\nlive.mp3\nhttp://bad.com/film\n" +
    "#EXTINF:-1,https://private/\n/music.aac\nfile:///etc/hosts"), [
    {url:"https://radio.example/streams/live.mp3",name:"News"},
    {url:"https://radio.example/music.aac",name:"Track 2"},
  ]);
  assert.deepEqual(parseItems(list, "#EXTM3U\n#EXT-X-MEDIA-SEQUENCE:1\n1.ts\n2.ts"), [list]);
  assert.equal(parseItems(list, Array.from({length:700}, (_,i) => i + ".mp3").join("\n")).length, 500);
  assert.deepEqual(parseItems({...list,kind:"feed"}, "<!DOCTYPE rss><rss/>"), []);
});
test("Server credentials never accompany source fetches and oversized bodies fail", async t => {
  const fetch = t.mock.method(globalThis,"fetch", async () => new Response("channel.mp3"));
  assert.equal((await browse(list))[0].name, "Track 1");
  const options = fetch.mock.calls[0].arguments[1];
  assert.equal(options.redirect, "error");
  assert.equal(options.credentials, "omit");
  assert.equal(options.headers, undefined);
  fetch.mock.mockImplementation(async () => new Response("x".repeat(2097153)));
  await assert.rejects(browse(list));
  fetch.mock.mockImplementation(async () => new Response("", {headers:{"Content-Length":"4000000"}}));
  await assert.rejects(browse(list));
  assert.equal((await browse({...list,kind:"media"}))[0].url, list.url);
  assert.equal(fetch.mock.callCount(), 3);
});
