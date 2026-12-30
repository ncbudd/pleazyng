// SPDX-License-Identifier: GPL-3.0-or-later
import test from "node:test";
import assert from "node:assert/strict";
import { capture } from "../web/record.js";

const source = {kind:"media",url:"https://example.org/stream.ts"};
const packets = new Uint8Array(188*30);
for (let i=0; i<packets.length; i+=188) packets[i]=0x47;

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
  for (const url of ["http://a/x.ts","https://a/x.ts?key=t","https://b:c@a/x.ts","https://a/x.m3u8"])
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
