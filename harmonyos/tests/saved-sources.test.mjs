import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {stripTypeScriptTypes} from "node:module";
import test from "node:test";

const raw = readFileSync(new URL("../entry/src/main/ets/pages/SavedSources.ets", import.meta.url), "utf8");
const {playlistSources, publicSource, savedSources} = await import("data:text/javascript;base64," +
  Buffer.from(stripTypeScriptTypes(raw)).toString("base64"));

const address = "https://media.example/feeds/radio.m3u";
test("Named, bounded device library excludes authentication and duplicate entries", () => {
  const row = publicSource("Radio", address, "playlist", true);
  assert.deepEqual(savedSources(JSON.stringify([row])), [row]);
  for (const url of ["file:///system", "http://insecure.example", "https://who:pw@media.example/", address+"?pin=abc"]) {
    assert.throws(() => publicSource("test",url,"audio",false));
  }
  for (const input of ["invalid", "[null]", JSON.stringify([row,row]), JSON.stringify([{...row,kind:"unknown"}])])
    assert.throws(() => savedSources(input));
});

test("Playlist drops unsafe and duplicate tracks and keeps HLS intact", () => {
  const result = playlistSources("#EXTM3U\n#EXTINF:30,One\r\none.mp3\none.mp3\n/next.mp4\n//s.site/path\n" +
    "javascript:alert(1)\nhttps://invalid:pwd@media.example/b.mp4\nhttp://downgrade.org/x\n", address);
  assert.deepEqual(result.map(r => [r.kind,r.address,r.title]), [
    ["audio","https://media.example/feeds/one.mp3","One"],
    ["video","https://media.example/next.mp4","Track 2"],
  ]);
  assert.equal(playlistSources("#EXTM3U\n#EXT-X-TARGETDURATION:10\nfirst.ts",address)[0].address,address);
  assert.equal(playlistSources(Array.from({length:400},(_,i)=>i+".mp3").join("\n"),address).length,300);
});
