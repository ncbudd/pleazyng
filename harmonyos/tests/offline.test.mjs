// SPDX-License-Identifier: GPL-3.0-or-later
import assert from "node:assert/strict";
import * as native from "node:fs";
import {execFileSync, spawnSync} from "node:child_process";
import {tmpdir} from "node:os";
import {join} from "node:path";
import {stripTypeScriptTypes} from "node:module";
import test from "node:test";

// Run the actual ArkTS download logic with real temporary files and fake NetworkKit.
const source = ["SavedSources","TransportStream","OfflineFiles"].map(name => stripTypeScriptTypes(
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
// Run the lifecycle callbacks from the page with ArkUI decorators removed.
// The view stays mounted when the player hides it or the app backgrounds.
const page = native.readFileSync(new URL("../entry/src/main/ets/pages/PodcastBrowser.ets",import.meta.url),"utf8")
  .split("  build() {")[0].replace(/^import .*$/gm,"")
  .replace("@Component","").replace("export struct PodcastBrowser","export class PodcastBrowser")
  .replace(/@State |@Prop @Watch\('[^']+'\) /g,"") + "}";
const {TransportStream, OfflineFiles, canRecord, extension, fs, http, PodcastBrowser} = await import("data:text/javascript;base64," +
  Buffer.from(harness + "\n" + source + "\n" + stripTypeScriptTypes(page)).toString("base64"));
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

const channel = {...entry,kind:"video",address:"https://example.org/live.ts"};
function stream() {
  const events = {};
  let reply, fail, destroyed = false;
  const promise = new Promise((resolve, reject) => { reply = resolve; fail = reject; });
  http.createHttp = () => ({
    on:(event,callback) => { events[event] = callback; },
    requestInStream:(url,options) => {
      assert.equal(url,channel.address);
      assert.equal(options.usingCache,false);
      return promise;
    },
    destroy:() => { destroyed = true; fail(new Error("closed")); },
  });
  return {events,reply,fail,destroyed:() => destroyed};
}

function packet(pid, bytes) {
  const data = new Uint8Array(188).fill(255);
  data.set([71,64 | (pid >> 8),pid & 255,16,...bytes]);
  return data;
}
function sequence() {
  const result = new Uint8Array(188*3);
  result.set(packet(0,[0,0,0xb0,0x0d,0,1,0xc1,0,0,0,1,0xf0,0]));
  result.set(packet(4096,[0,2,0xb0,0x12,0,1,0xc1,0,0,0xe1,0,0xf0,0,2,0xe1,0,0xf0,0]),188);
  result.set(packet(256,[0,0,1,0xe0,0,0,0x80,0,0]),376);
  return result;
}

test("only saved public HTTPS video TS sources enable recording", () => {
  assert.ok(canRecord(channel));
  assert.ok(!canRecord({...channel,kind:"audio"}));
  assert.ok(!canRecord({...channel,address:"https://example.org/list.m3u8"}));
  assert.throws(() => canRecord({...channel,address:channel.address+"?key=secret"}));
  assert.equal(extension(channel),"");
});

test("manual stop trims the partial packet, publishes once and survives reopening", async t => {
  const {dir,cache,downloads} = fixture(t);
  const wire = stream();
  const pending = downloads.record(channel,cache,() => {});
  await assert.rejects(downloads.download(entry,cache));
  await assert.rejects(downloads.record(channel,cache,() => {}));
  wire.events.headersReceive({"HTTP/1.1 200 OK":"","content-type":"video/MP2T"});
  const data = sequence();
  for (const byte of data) wire.events.dataReceive(new Uint8Array([byte]).buffer);
  wire.events.dataReceive(data.slice(0,75).buffer);
  assert.deepEqual(downloads.list(),[]);
  downloads.stopRecording();
  await pending;
  assert.ok(wire.destroyed());
  wire.events.dataReceive(data.buffer);
  const reopened = new OfflineFiles(dir);
  const [copy] = reopened.list();
  assert.equal(copy.size,data.length);
  assert.ok(!copy.audio && copy.key.endsWith(".ts") && !copy.key.includes("example.org"));
  assert.deepEqual([...native.readFileSync(reopened.path(copy.key))],[...data]);
  reopened.remove(copy.key);
  assert.deepEqual(native.readdirSync(cache),[]);
});

test("end and response can arrive in either order, quota stops on a full packet", async t => {
  const {dir} = fixture(t);
  for (const mode of ["code-first","end-first","quota"]) {
    const wire = stream();
    const fd = native.openSync(join(dir,mode),"wx");
    try {
      const sink = new TransportStream(fd, mode === "quota" ? 564 : 5000, () => {});
      const pending = sink.capture(channel.address);
      wire.events.headersReceive({"content-type":"video/mp2t"});
      if (mode === "code-first") { wire.reply(200); await Promise.resolve(); }
      wire.events.dataReceive(sequence().buffer);
      if (mode !== "quota") wire.events.dataEnd();
      if (mode === "end-first") wire.reply(200);
      assert.equal(await pending,564);
      assert.equal(native.fstatSync(fd).size,564);
      assert.ok(wire.destroyed());
    } finally { native.closeSync(fd); }
  }
});

test("discard, late cancellation, invalid packets and network or storage failures leave no clip",async t => {
  const {cache,downloads} = fixture(t);
  for (const mode of ["discard","late","empty","html","status","header","sync","scrambled","no-map","no-video",
    "partial","disconnect","bad-adaptation","short-write","during-sync","slow-disk"]) {
    const wire = stream();
    if (mode === "short-write") t.mock.method(fs,"write",async () => 1);
    if (mode === "during-sync") t.mock.method(fs,"fsync",async () => downloads.cancel());
    const pending = downloads.record(channel,cache,() => {});
    const data = sequence();
    if (mode === "sync") data[188] = 0;
    if (mode === "scrambled") data[3] |= 0x80;
    if (mode === "no-map") data[193] = 1;
    if (mode === "no-video") data[383] = 0xc0;
    if (mode === "bad-adaptation") { data[3] = 48; data[4] = 255; }
    const headers = {"content-type":mode === "html" ? "text/html" : "video/mp2t"};
    if (mode === "header") headers["HTTP/2 403"] = "";
    wire.events.headersReceive(headers);
    if (mode !== "empty") wire.events.dataReceive(data.buffer);
    if (mode === "slow-disk") for (let i=0;i<4000;i++) wire.events.dataReceive(data.buffer);
    if (mode === "discard") downloads.cancel();
    else if (mode === "late") { downloads.stopRecording(); downloads.cancel(); }
    else if (mode === "disconnect") wire.fail(new Error("offline"));
    else {
      if (mode === "partial") wire.events.dataReceive(data.slice(0,1).buffer);
      wire.events.dataEnd();
      wire.reply(mode === "status" ? 503 : 200);
    }
    await assert.rejects(pending,mode);
    t.mock.restoreAll();
    assert.ok(wire.destroyed(),mode);
    assert.deepEqual(downloads.list(),[],mode);
    assert.deepEqual(native.readdirSync(cache),[],mode);
  }
});

test("decode captured MPEG-TS after irregular network splits", {
  skip:spawnSync("ffmpeg",["-version"]).status !== 0
},async t => {
  const {cache,downloads} = fixture(t);
  const ts = execFileSync("ffmpeg",["-v","error","-f","lavfi","-i","testsrc2=s=192x108:r=24","-t","2",
    "-c:v","mpeg2video","-g","12","-f","mpegts","pipe:1"]);
  const wire = stream();
  const sizes = [];
  const pending = downloads.record(channel, cache, n => sizes.push(n));
  wire.events.headersReceive({"content-type":"video/mp2t"});
  for(let i=0;i<ts.length;i+=733) wire.events.dataReceive(Uint8Array.from(ts.subarray(i,i+733)).buffer);
  wire.events.dataEnd();
  wire.reply(200);
  await pending;
  const [copy] = downloads.list();
  assert.equal(copy.size,sizes.at(-1));
  assert.ok(sizes.length > 1);
  const frames = execFileSync("ffmpeg",["-v","error","-xerror","-i",downloads.path(copy.key),"-f","framemd5","-"],
    {encoding:"utf8"}).split("\n").filter(line => line.startsWith("0,"));
  assert.equal(frames.length,48);
});

test("hiding the mounted page aborts capture and invalidates a pending feed without publishing",async t => {
  const {cache,downloads} = fixture(t);
  const view = new PodcastBrowser();
  view.files = downloads;
  view.alive = true;
  view.pageActive = true;
  view.getUIContext = () => ({getHostContext:() => ({cacheDir:cache})});
  const wire = stream();
  const pending = view.record(channel);
  wire.events.headersReceive({"content-type":"video/mp2t"});
  wire.events.dataReceive(sequence().buffer);
  let feedAborted = false;
  view.active = {destroy:() => { feedAborted = true; }};
  view.loading = true;
  view.pageActive = false;
  view.pageVisibilityChanged();
  await pending;
  assert.ok(wire.destroyed() && feedAborted);
  assert.equal(view.loading,false);
  assert.equal(view.recording,false);
  assert.match(view.status,/discarded/);
  assert.deepEqual(downloads.list(),[]);
  assert.deepEqual(native.readdirSync(cache),[]);
  view.pageActive = true;
  const retry = stream();
  const saving = view.record(channel);
  retry.events.headersReceive({"content-type":"video/mp2t"});
  retry.events.dataReceive(sequence().buffer);
  downloads.stopRecording();
  await saving;
  assert.equal(view.copies.length,1);
});
