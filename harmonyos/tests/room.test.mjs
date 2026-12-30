// SPDX-License-Identifier: GPL-3.0-or-later
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {stripTypeScriptTypes} from "node:module";
import test from "node:test";

const source = readFileSync(new URL("../entry/src/main/ets/pages/WatchRoom.ets", import.meta.url), "utf8");
const stubs = "export const webSocket={}; const media={SeekMode:{SEEK_CLOSEST:2}};\n";
const {WatchRoom, webSocket, roomEndpoint} = await import("data:text/javascript;base64," +
  Buffer.from(stubs + stripTypeScriptTypes(source.replace(/^import .*$/gm,""))).toString("base64"));

const code = "23A456";
const description = {kind:"video",title:"News",durationMs:60000};
function start(t, host, title="News") {
  const sent = [], handlers = {}, notices = [];
  const player = {duration:60000,currentTime:0,state:"paused",url:"https://secret/video",
    async play() { this.state = "playing"; }, async pause() { this.state = "paused"; },
    seek(n) { this.currentTime = n; }};
  webSocket.createWebSocket = () => ({
    on(name, handler) { handlers[name] = handler; },
    async connect(url) { assert.equal(url,roomEndpoint(code,"na")); handlers.open(); return true; },
    async send(payload) { assert.ok(!payload.includes("secret")); sent.push(JSON.parse(payload)); return true; },
    async close() {},
  });
  const client = new WatchRoom(player,"Viewer",title,host ? "" : "23a-456","na", (...args) => notices.push(args));
  t.after(() => client.leave());
  client.open();
  const receive = msg => handlers.message(undefined,JSON.stringify(msg));
  receive({type:"pong",id:sent[0].id,serverTime:Date.now()});
  assert.equal(sent[1].type,host ? "create" : "join");
  const participants = [{peerId:"user",host,connected:true}];
  if (!host) participants.push({peerId:"owner",host:true,connected:true});
  const room = {code,participants,phase:host ? "idle" : "paused",rate:1,
    epoch:host ? 0 : 1,rev:1,atMs:Date.now(),positionMs:0};
  receive({type:"joined",code,room,media:host ? null : description,you:{peerId:"user"}});
  return {client,sent,receive,player,room,notices};
}

test("normal speed hosting publishes a minimal descriptor and sends host commands",t => {
  const {client,sent,receive,room} = start(t,true);
  assert.deepEqual(sent[2],{type:"setMedia",media:description,positionMs:0});
  receive({...room,type:"room",rev:2,epoch:1,media:description,phase:"paused"});
  client.control();
  client.control(1234);
  assert.deepEqual(sent.slice(-2),[{type:"play"},{type:"seek",positionMs:1234}]);
});

test("guests follow snapshots, ignore old revisions and cannot command the host",async t => {
  const {client,sent,receive,player,room} = start(t,false);
  const count = sent.length;
  client.control(500);
  client.control();
  assert.equal(sent.length,count);
  receive({...room,type:"room",rev:2,phase:"playing",positionMs:2300,atMs:Date.now()});
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(player.state,"playing");
  assert.ok(Math.abs(player.currentTime - 2300) < 650);
  receive({...room,type:"room",rev:3,positionMs:9400});
  receive({...room,type:"room",rev:2,positionMs:500});
  assert.equal(player.state,"paused");
  assert.equal(player.currentTime,9400);
  client.leave();
  receive({...room,type:"room",rev:4,positionMs:3000});
  assert.equal(player.currentTime,9400);
});

test("reject unrelated videos, excessive duration differences and unknown relay codes",t => {
  assert.throws(() => roomEndpoint("invalid","na"));
  assert.equal(start(t,false,"another").notices.at(-1)[1],true);
  const {receive,room,notices} = start(t,false);
  receive({...room,type:"room",epoch:2,rev:2,media:{...description,durationMs:61501}});
  assert.equal(notices.at(-1)[1],true);
});
