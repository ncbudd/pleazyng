// SPDX-License-Identifier: GPL-3.0-or-later
import assert from "node:assert/strict";
import * as native from "node:fs";
import {tmpdir} from "node:os";
import {join} from "node:path";
import {stripTypeScriptTypes} from "node:module";
import test from "node:test";

// Run the actual ArkTS download logic with real temporary files and fake NetworkKit.
const source = ["SavedSources","OfflineFiles"].map(name => stripTypeScriptTypes(
  native.readFileSync(new URL("../entry/src/main/ets/pages/" + name + ".ets", import.meta.url),"utf8")
    .replace(/^import .*$/gm,""))).join("\n");
const harness = [
  'import * as native from "node:fs";',
  'import {randomUUID} from "node:crypto";',
  'const util = {generateRandomUUID:randomUUID};',
  'export const http = {RequestMethod:{GET:"GET"},HttpDataType:{ARRAY_BUFFER:"bytes"}};',
  'export const fs = {...native,OpenMode:{CREATE:1,WRITE_ONLY:2,TRUNC:4},',
  '  accessSync:native.existsSync,listFileSync:native.readdirSync,',
  '  openSync:path => ({fd:native.openSync(path,"wx")}),closeSync:file => native.closeSync(file.fd),',
  '  write:async(fd,data) => native.writeSync(fd,new Uint8Array(data)),fsync:async fd => native.fsyncSync(fd)};'
].join("\n");
const {OfflineFiles, extension, fs, http} = await import("data:text/javascript;base64," +
  Buffer.from(harness + "\n" + source).toString("base64"));
const entry = {address:"https://example.org/show.mp3",title:"Test / Podcast",kind:"audio",favorite:false};
const data = new Uint8Array([1,2,3,4]);
const response = {responseCode:200,header:{"content-type":"audio/mpeg","content-length":"4"},result:data.buffer};

function fixture(t) {
  const dir = native.mkdtempSync(join(tmpdir(),"pleazyng-offline-"));
  t.after(() => native.rmSync(dir,{recursive:true,force:true}));
  const cache = join(dir,"cache");
  native.mkdirSync(cache);
  const downloads = new OfflineFiles(dir);
  http.createHttp = () => ({request:async () => response,destroy:() => {}});
  return {dir,cache,downloads};
}

test("a file survives reopening and is independently removable without storing its source", async t => {
  const {dir,cache,downloads} = fixture(t);
  await downloads.download(entry,cache);
  const reopened = new OfflineFiles(dir);
  const [copy] = reopened.list();
  assert.equal(copy.title,"Test _ Podcast");
  assert.equal(copy.audio,true);
  assert.equal(copy.size,4);
  assert.ok(!copy.key.includes("example.org"));
  assert.deepEqual([...native.readFileSync(reopened.path(copy.key))],[...data]);
  assert.throws(() => reopened.remove("../media.mp4"));
  reopened.remove(copy.key);
  assert.deepEqual(reopened.list(),[]);
  assert.deepEqual(native.readdirSync(cache),[]);
});

test("a cancellation, bad media response or partial file never publishes",async t => {
  const {cache,downloads} = fixture(t);
  const active = downloads.download(entry,cache);
  downloads.cancel();
  await assert.rejects(active);
  for (const change of [{responseCode:404},{header:{"Content-Length":"10"}},
    {header:{"content-type":"text/html"}},{result:new ArrayBuffer(0)}]) {
    http.createHttp = () => ({request:async () => ({...response,...change}),destroy:() => {}});
    await assert.rejects(downloads.download(entry,cache));
  }
  http.createHttp = () => ({request:async () => response,destroy:() => {}});
  t.mock.method(fs,"write",async () => 1);
  await assert.rejects(downloads.download(entry,cache));
  assert.deepEqual(downloads.list(),[]);
  assert.deepEqual(native.readdirSync(cache),[]);
});

test("storage and source restrictions apply before publishing any extra copies",async t => {
  const {cache,downloads} = fixture(t);
  assert.throws(() => extension({...entry,address:entry.address+"?secret=abc"}));
  assert.equal(extension({...entry,kind:"feed"}),"");
  assert.equal(extension({...entry,address:"https://host/live.m3u8"}),"");
  for (let i=0;i<32;i++) await downloads.download(entry,cache);
  await assert.rejects(downloads.download(entry,cache));
  assert.equal(downloads.list().length,32);
});
