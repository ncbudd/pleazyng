import assert from "node:assert/strict";
import test from "node:test";
import {playWithRecovery} from "../web/recovery.js";

test("one local alternate on decoder rejection, preserving resume and completion", async () => {
  const opened = [];
  let complete = 0;
  const video = {play: async () => {}, currentTime: 32, duration: 80};
  await playWithRecovery({video, mediaURL: "direct", fallbackURL: "safe", current: () => true,
    source: u => opened.push(u), onComplete: () => ++complete, start() {}, message() {}});
  const stale = video.onerror;
  video.error = {code: 3};
  await stale();
  await stale();
  video.currentTime = 0;
  video.onloadedmetadata();
  assert.equal(video.currentTime, 32);
  await video.onerror();
  assert.deepEqual(opened, ["direct", "safe"]);
  video.ended = true;
  video.onended();
  assert.equal(complete, 1);
});

test("network failures and replaced opens cannot trigger conversion", async () => {
  let current = true;
  const video = {play: async () => {}, error: {code: 2}};
  await playWithRecovery({video, mediaURL: "direct", fallbackURL: "safe", current: () => current,
    source() {}, start() {}, message() {}});
  video.onerror();
  current = false;
  video.error.code = 4;
  video.onerror();
  assert.equal(video.src, "direct");
});
