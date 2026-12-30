// SPDX-License-Identifier: GPL-3.0-or-later
import test from "node:test";
import assert from "node:assert/strict";
import { relay, snapshot, target } from "../web/room.js";

const host = {peerId:"owner",host:true,connected:true};
const viewer = {peerId:"user",host:false,connected:true};
const room = {code:"23A456",rev:1,epoch:1,participants:[host,viewer],phase:"paused",
  atMs:1000,positionMs:2300,rate:1};
const media = {kind:"video",title:"Movie",durationMs:60000};
const joined = {type:"joined",room,media,code:room.code,you:{peerId:"user"}};
const accept = (msg, prev) => snapshot(msg, prev, room.code, "Movie", 60000);

test("room codes select fixed regional relays", () => {
  for (const [code,region] of [["23A456","na"],["A3A456","eu"],["H3A456","asia"]])
    assert.equal(relay(code, "other"), "wss://" + region + ".relay.openwatch.party/v1/ws");
  for (const code of ["IO1234", "Z3A456", "123", "https://", ""]) assert.throws(() => relay(code,"other"));
});

test("only exact titles and matching versions enter a room", () => {
  const ok = accept(joined);
  assert.equal(ok.host, false);
  assert.equal(ok.count, 2);
  for (const change of [{title:"movie"},{durationMs:61501},{kind:"url"},{durationMs:NaN}])
    assert.throws(() => accept({...joined,media:{...media,...change}}));
  assert.equal(accept({...joined,media:{...media,durationMs:58500}}).length,58500);
  for (const change of [{code:"23A457"},{participants:[host,host,viewer]}, {participants:[host]},
      {rate:3},{positionMs:60001},{positionMs:-1},{phase:"bad"},{rev:0}])
    assert.throws(() => accept({...joined,room:{...room,...change}}));
});

test("snapshots ignore stale updates, follow relay time and require a match on each new epoch", () => {
  const initial = accept(joined);
  const playing = accept({...room,type:"room",rev:3,phase:"playing",rate:1.5},initial);
  assert.equal(accept({...room,type:"room",rev:2},playing),playing);
  assert.deepEqual(target(playing,900),{playing:false,position:2300});
  assert.deepEqual(target(playing,2000),{playing:true,position:3800});
  assert.deepEqual(target(playing,60000),{playing:true,position:60000});
  assert.throws(() => accept({...room,type:"room",rev:4,epoch:2},playing));
  assert.equal(accept({...room,type:"room",rev:4,epoch:2,media},playing).epoch,2);
});
