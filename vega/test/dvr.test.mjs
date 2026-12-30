import assert from "node:assert/strict";
import test from "node:test";
import { connect } from "../web/library.js";
const program = {Id:"id", ChannelId:"news", Name:"News", StartDate:"2027-01-10T12:00:00Z"};
const defaults = {ProgramId:"id",ChannelId:"news", StartDate:program.StartDate,
  EndDate:"2027-01-10T13:00:00Z",PrePaddingSeconds:90};
const guide = {Items:[program,{...program,Id:"../bad"},{...program,Id:"other",TimerId:"pending"}],TotalRecordCount:70};

async function session(t, provider, ...replies) {
  const calls = [];
  replies.unshift({User:{Id:"user"}, AccessToken:"auth"});
  t.mock.method(globalThis,"fetch",async (url, options) => {
    calls.push({url,...options});
    const value = replies.shift();
    return value == null ? new Response(null,{status:204}) : Response.json(value);
  });
  const client = await connect(provider,"https://host.example/base", "user","pw");
  return {client,calls};
}

test("Jellyfin uses confirmed server defaults, omits unsafe IDs and rejects duplicate submissions", async t => {
  const {client,calls} = await session(t,"Jellyfin", guide, defaults, null);
  const page = await client.dvr.load(false);
  assert.equal(page.rows.length,2);
  assert.equal(page.more,true);
  assert.equal(page.rows[1].prepare,null);
  const plan = await page.rows[0].prepare();
  assert.equal(calls.length,3);
  assert.match(plan.message,/News/);
  await plan.confirm();
  await assert.rejects(plan.confirm());
  assert.equal(calls.length,4);
  assert.deepEqual(JSON.parse(calls[3].body),defaults);
  assert.equal(calls[3].method,"POST");
  assert.equal(calls[3].url,"https://host.example/base/LiveTv/Timers");
});

test("Emby keeps timer changes on the connected server and invalidates old confirmations",async t => {
  const {client,calls} = await session(t,"Emby",guide,{...defaults,ChannelId:"different"},guide,defaults,{Items:[program]});
  await assert.rejects((await client.dvr.load(false)).rows[0].prepare());
  const old = await (await client.dvr.load(false)).rows[0].prepare();
  const cancel = await (await client.dvr.load(true)).rows[0].prepare();
  await assert.rejects(old.confirm());
  await cancel.confirm();
  assert.equal(calls.at(-1).method,"DELETE");
  assert.equal(calls.at(-1).url,"https://host.example/base/LiveTv/Timers/id");
  assert.equal(calls.at(-1).headers["X-Emby-Token"],"auth");
  await client.logout();
  await assert.rejects(client.dvr.load(true));
});
