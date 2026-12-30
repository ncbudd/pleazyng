import test from "node:test";
import assert from "node:assert/strict";
import { fetchFile } from "../web/offline.js";

const file = {kind:"media", url:"https://media.example/local.mp3"};
const get = (item, signal = new AbortController().signal, report = () => {}) => fetchFile(item, signal, report);
test("Only direct public audio and video files can enter offline storage", async t => {
  const read = t.mock.method(globalThis, "fetch", async () => new Response("abc", {
    headers:{"Content-Type":"audio/mpeg", "Content-Length":"3"},
  }));
  for (const url of ["http://media.example/q.mp3",file.url+"?token=t",file.url+"#private",
    "https://x:y@media.example/o.mp4","https://media.example/x.m3u8", "file:///tmp/sample.mp4"]) {
    await assert.rejects(get({...file,url}));
  }
  await assert.rejects(get({...file,kind:"feed"}));
  assert.equal(read.mock.callCount(),0);
  const progress = [];
  const saved = await get(file, undefined, n => progress.push(n));
  assert.deepEqual(progress,[3]);
  assert.equal(await saved.text(),"abc");
  assert.equal(saved.type,"audio/mpeg");
  const request = read.mock.calls[0].arguments[1];
  assert.equal(request.credentials,"omit");
  assert.equal(request.redirect,"error");
  assert.equal(request.headers,undefined);
});

test("Cancelled, partial, oversized and mislabelled files do not get a playable blob", async t => {
  const read = t.mock.method(globalThis, "fetch", async () => new Response("abc"));
  const controller = new AbortController();
  controller.abort();
  await assert.rejects(get(file,controller.signal));
  for (const options of [{headers:{"Content-Length":"12"}}, {status:206}, {headers:{"Content-Type":"text/html"}},
    {headers:{"Content-Length":String(65*1024*1024)}}]) {
    read.mock.mockImplementation(async () => new Response("abc",options));
    await assert.rejects(get(file));
  }
});
