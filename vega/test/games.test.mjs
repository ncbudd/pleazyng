import assert from "node:assert/strict";
import test from "node:test";
import { readGames, rememberGame } from "../web/games.js";
import { gameInvite, namedGame } from "../gameInvite.ts";

test("provider-specific games, recents, favorites and bounded storage", () => {
  let rows = rememberGame([], "steam", "Drive");
  rows[0].favorite = true;
  rows = rememberGame(rows, "moonlight", "Drive");
  rows = rememberGame(rows, "steam", " DRIVE ");
  assert.deepEqual(readGames(JSON.stringify(rows)), [
    {name:"DRIVE", protocol:"steam", favorite:true}, {name:"Drive", protocol:"moonlight", favorite:false},
  ]);
  for (let i = 2; i < 48; ++i) rows = rememberGame(rows, "steam", "Game " + i);
  assert.throws(() => rememberGame(rows, "steam", "Overflow"));
  assert.equal(rememberGame(rows, "steam", "Drive").length, 48);
});
test("no invitations or extra fields in the saved game schema", () => {
  const row = {name:"Pasture", protocol:"steam", favorite:true};
  for (const name of ["", "https://games.example/", "#invite", "a".repeat(43), "a".repeat(64)]) {
    assert.throws(() => rememberGame([], "steam", name));
  }
  for (const item of [{...row, url:"private"}, {...row, protocol:"other"}, {...row, favorite:1}])
    assert.throws(() => readGames(JSON.stringify([item])));
  assert.throws(() => readGames(JSON.stringify([row, row])));
  const check = (protocol, url) => gameInvite(JSON.stringify({type:"gameInvite", protocol, url}));
  const url = "https://pc.example/moonlight#" + "a".repeat(64);
  assert.equal(check("moonlight", url).url, url);
  assert.equal(check("steam", url), undefined);
  assert.equal(check("steam", "https://pc.example/#wrong"), undefined);
});

test("Vega survives home view remounts without persisting or cross-launching invites", () => {
  const sessions = new Map();
  const key = "steam:drive";
  const url = "https://game.example/#" + "a".repeat(64);
  assert.equal(namedGame(sessions, key, "steam", url).url, url);
  assert.deepEqual([...sessions.keys()], [key]);
  assert.equal(namedGame(sessions, key, "moonlight"), undefined);
  assert.equal(namedGame(sessions, key, "steam", url + "x"), undefined);
  assert.equal(namedGame(sessions, key, "steam").url, url);
  assert.equal(namedGame(new Map(), key, "steam"), undefined);
  sessions.delete(key);
  assert.equal(namedGame(sessions, key, "steam"), undefined);
});
