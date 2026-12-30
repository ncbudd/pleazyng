// SPDX-License-Identifier: GPL-3.0-or-later
import test from "node:test";
import assert from "node:assert/strict";
import { remoteFile } from "../../browser/remote-file.js";

test("HTTPS books and captions reject unsafe addresses without a request", async t => {
  const fake = t.mock.method(globalThis, "fetch", async () => new Response("unexpected"));
  const controller = new AbortController();
  for (const value of ["http://host/a.srt", "https://user@host/a.srt", "https://host/a.srt#secret",
    "https://host/srt", "https://host/x.txt", "https://host/base.srt/redirect", "file:///a.srt"])
    await assert.rejects(remoteFile(value, "caption", controller.signal));
  assert.equal(fake.mock.callCount(), 0);
});

test("book downloads omit credentials, respect size bounds and cancel excess chunks", async t => {
  const url = "https://host/item.EPUB?test=1";
  let response;
  t.mock.method(globalThis, "fetch", async (address, options) => {
    assert.equal(options.credentials, "omit");
    assert.equal(options.redirect, "error");
    assert.equal(options.referrerPolicy, "no-referrer");
    assert.equal(options.cache, "no-store");
    return response;
  });
  response = new Response("example");
  assert.equal((await remoteFile(url, "book")).name, "remote.epub");
  response = new Response("not complete", {status:206});
  await assert.rejects(remoteFile(url, "book"));
  response = new Response("ignored", {headers:{"Content-Length":"67108865"}});
  await assert.rejects(remoteFile(url, "book"));
  let cancelled = false;
  response = new Response(new ReadableStream({
    pull(c) { c.enqueue(new Uint8Array(512 * 1024)); },
    cancel() { cancelled = true; },
  }));
  await assert.rejects(remoteFile("https://host/a.vtt", "caption"));
  assert.ok(cancelled);
});
