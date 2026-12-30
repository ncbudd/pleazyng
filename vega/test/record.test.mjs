// SPDX-License-Identifier: GPL-3.0-or-later
import test from "node:test";
import assert from "node:assert/strict";
import { capture, recordingWindow } from "../web/record.js";

const source = {kind:"media",url:"https://example.org/stream.ts"};
const packets = new Uint8Array(188*30);
for (let i=0; i<packets.length; i+=188) { packets[i]=0x47; packets[i+3]=0x10; }

test("capture accepts split transport packets and sends no session data", async t => {
  const request = t.mock.method(globalThis,"fetch",async () => new Response(new ReadableStream({
    start(c) { c.enqueue(packets.slice(0,301)); c.enqueue(packets.slice(301)); c.close(); },
  })));
  const result = await capture(source, new AbortController(), () => {});
  const options = request.mock.calls[0].arguments[1];
  assert.equal(options.redirect,"error");
  assert.equal(options.credentials,"omit");
  assert.equal(options.referrerPolicy,"no-referrer");
  assert.equal(result.type,"video/mp2t");
  assert.deepEqual(new Uint8Array(await result.arrayBuffer()),packets);
});

test("invalid streams, partial responses and non-public addresses never reach storage", async t => {
  let reply;
  const request = t.mock.method(globalThis,"fetch",async () => reply);
  for (const url of ["http://a/x.ts","https://a/x.ts?key=t","https://b:c@a/x.ts","https://a/x.m3u"])
    await assert.rejects(capture({...source,url}, new AbortController(), () => {}));
  assert.equal(request.mock.callCount(),0);
  const corrupt = packets.slice();
  corrupt[1880] = 0;
  for (const response of [new Response(corrupt),new Response(packets.slice(1)),new Response(packets.slice(0,-1)),
    new Response(packets,{status:404}),new Response(packets,{headers:{"Content-Length":"7000"}})]) {
    reply = response;
    await assert.rejects(capture(source,new AbortController(),() => {}));
  }
});

test("stop saves only full packets and discard never publishes",async t => {
  t.mock.method(globalThis,"fetch",async () => new Response(packets.slice(0,-10)));
  for (const reason of ["save","discard","timeout"]) {
    const ctrl = new AbortController();
    const result = capture(source, ctrl, () => ctrl.abort(reason));
    if (reason === "save") assert.equal((await result).size,29*188);
    else await assert.rejects(result);
  }
});

const hls = {...source,url:"https://example.org/live/index.m3u8"};
const playlist = (seq, names, ended=true) => [
  "#EXTM3U","#EXT-X-VERSION:3","#EXT-X-TARGETDURATION:2","#EXT-X-MEDIA-SEQUENCE:"+seq,
  ...names.flatMap(name => ["#EXTINF:2.000,",name]), ended ? "#EXT-X-ENDLIST" : "",
].join("\r\n");

test("HLS accounts for fractional milliseconds before selecting whole segments", async () => {
  const {mediaPlaylist} = await import("../web/hls.js");
  const parse = value => mediaPlaylist(playlist(0,["a.ts"]).replace("2.000,",value+","),new URL(hls.url));
  assert.equal(parse("2.0000001").segments[0].duration,2001);
  assert.equal(parse("2.001000").segments[0].duration,2001);
  assert.throws(()=>parse("60.00001"));
});

test("clear HLS VOD respects duration, path resolution and request isolation", async t => {
  const visited = [];
  t.mock.method(globalThis,"fetch",async (url,options) => {
    visited.push(url);
    assert.equal(options.redirect,"error");
    assert.equal(options.credentials,"omit");
    assert.equal(options.referrerPolicy,"no-referrer");
    assert.equal(options.cache,"no-store");
    return new Response(url === hls.url ? playlist(50,["a.ts","/b.ts","c.ts"]) : packets);
  });
  const result = await capture(hls,new AbortController(),()=>{},5000);
  assert.equal(result.size,2*packets.length);
  assert.deepEqual(visited,[hls.url,"https://example.org/live/a.ts","https://example.org/b.ts"]);
});

test("live HLS starts near the edge and never appends overlapping segments twice", async t => {
  const visited = [];
  const lists = [playlist(1,["old.ts","a.ts","b.ts","c.ts"],false),playlist(3,["b.ts","c.ts","d.ts"])];
  t.mock.method(globalThis,"fetch",async url => {
    if (url === hls.url) return new Response(lists.shift());
    visited.push(url.split("/").pop());
    return new Response(packets);
  });
  const result = await capture(hls,new AbortController(),()=>{});
  assert.equal(result.size,4*packets.length);
  assert.deepEqual(visited,["a.ts","b.ts","c.ts","d.ts"]);
});

test("unsupported manifests and unsafe segment paths fail before the first child", async t => {
  let body;
  t.mock.method(globalThis,"fetch",async url => {
    assert.equal(url,hls.url);
    return new Response(body);
  });
  const bad = ["//other.example/x.ts","https://other.example/x.ts","https://id@example.org/b.ts",
    "/x.ts?secret=1","../x.ts","x\\a.ts","%2e%2e/a.ts","a.ts#x","b.mp4","data:a.ts"];
  const tags = ["#EXT-X-KEY:METHOD=AES-128,URI=\"secret\"","#EXT-X-MAP:URI=\"i.mp4\"","#EXT-X-GAP",
    "#EXT-X-STREAM-INF:BANDWIDTH=10000","#EXT-X-BYTERANGE:123@0","#EXT-X-DISCONTINUITY"];
  for (body of [...bad.map(b => playlist(0,["a.ts",b])),
    ...tags.map(tag => playlist(0,["a.ts"]).replace("#EXTINF",tag+"\n#EXTINF")),
    playlist(0,["a.ts"]).replace("2.000,","NaN,"),playlist(Number.MAX_SAFE_INTEGER,["a.ts"]),
    playlist(0,["a.ts"]).replace("DURATION:2","DURATION:0"), "x".repeat(256*1024+1)])
    await assert.rejects(capture(hls,new AbortController(),()=>{}));
});

test("HLS stop retains whole segments only and invalid TS never publishes", async t => {
  let second;
  t.mock.method(globalThis,"fetch",async url => {
    if (url === hls.url) return new Response(playlist(0,["a.ts","b.ts"]));
    return url.endsWith("a.ts") ? new Response(packets) : second();
  });
  for (const reason of ["save","discard","timeout"]) {
    const control = new AbortController();
    second = () => { control.abort(reason); return new Response(packets.slice(0,10)); };
    const result = capture(hls,control,()=>{});
    if (reason === "save") assert.equal((await result).size,packets.length);
    else await assert.rejects(result);
  }
  const bad = packets.slice();
  bad[3] = 0xd0;
  for (const reply of [new Response(bad),new Response(packets.slice(0,-1)),new Response(packets,{status:206}),
    new Response(packets,{headers:{"content-length":String(packets.length+188)}})]) {
    second = () => reply;
    await assert.rejects(capture(hls,new AbortController(),()=>{}));
  }
});

test("one-shot windows cancel, expire, or shorten a late recording", async t => {
  t.mock.timers.enable({apis:["Date","setTimeout"]});
  for (const delay of [-1,0.5,1441,NaN])
    await assert.rejects(recordingWindow(delay,1,new AbortController().signal,()=>{}));
  const control = new AbortController();
  let countdown;
  const pending = recordingWindow(1440,1,control.signal,n=>{countdown=n;});
  assert.equal(countdown,86400);
  control.abort("discard");
  await assert.rejects(pending);
  const late = recordingWindow(1,1,new AbortController().signal,()=>{});
  t.mock.timers.tick(70000);
  assert.equal(await late,50000);
  const expired = recordingWindow(1,1,new AbortController().signal,()=>{});
  t.mock.timers.tick(120000);
  await assert.rejects(expired);
});

test("sliding windows reject missing segments and sequence resets", async () => {
  const {mediaPlaylist} = await import("../web/hls.js");
  for (const seq of [0, 6]) assert.throws(() =>
    mediaPlaylist(playlist(seq,["a.ts"]),new URL(hls.url),5));
});
