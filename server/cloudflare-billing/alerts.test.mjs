import test from 'node:test';
import assert from 'node:assert/strict';
import { DatabaseSync } from 'node:sqlite';
import { Accounts } from './accounts.mjs';

test('alerts are aggregate, bounded and independent of gift retry and auth results', async t=>{
  const db = new DatabaseSync(':memory:');
  t.after(()=>db.close());
  const pending=[], messages=[];
  const ctx={storage:{transactionSync:fn=>fn(),sql:{exec:(sql,...args)=>({toArray:()=>db.prepare(sql).all(...args)})}},
    waitUntil:promise=>pending.push(promise)};
  const env={BILLING_ALERT_TO:'admin@example.invalid',GIFT_FROM:'sender@example.invalid',RESEND_KEY:'fixture',
    BILLING_ROLLOUT:'{"PLEAZYNG_PLAY":"gifts"}',PLEAZYNG_PLAY:JSON.stringify({client_email:'fixture',private_key:'fixture'})};
  const accounts=new Accounts(ctx,env);
  t.mock.method(console,'warn',()=>{});
  t.mock.method(globalThis,'fetch',async (url,init)=>{
    messages.push({url,init});
    throw Error('fixture failure');
  });
  const request=()=>new Request('https://billing.invalid/account/v1/login?store=play',{
    method:'POST',headers:{'CF-Connecting-IP':'192.0.2.25'},body:'{"handle":"private-handle"}'});
  for(let i=0;i<11;i++) assert.equal((await accounts.fetch(request())).status,400);
  assert.equal(messages.length,0);
  assert.equal((await accounts.fetch(request())).status,400);
  assert.equal((await accounts.fetch(request())).status,429);
  assert.equal(messages.length,1);
  const order={status:'pending',ref:'private-order',email:'buyer@example.invalid'};
  const provider={check:async()=>{throw Error(order.email);}};
  for(let i=0;i<8;i++) assert.equal((await (await accounts.fulfill(order,provider)).json()).pending,true);
  await Promise.all(pending);
  assert.equal(messages.length,2);
  for(const {url,init} of messages) {
    assert.equal(url,'https://api.resend.com/emails');
    assert.equal(init.redirect,'error');
    assert.deepEqual(JSON.parse(init.body).to,['admin@example.invalid']);
    assert.doesNotMatch(init.body,/private|buyer|192\.0|fixture/);
  }
  const sandbox=new Accounts(ctx,{...env,sandboxOnly:true});
  db.exec('DELETE FROM billing_alerts');
  for(let i=0;i<4;i++) await sandbox.fulfill(order,provider);
  assert.equal(messages.length,2);
});

test('account errors and gift activity count independently and reset after the cooldown',async t=>{
  const db = new DatabaseSync(':memory:');
  t.after(()=>db.close());
  const tasks=[], subjects=[];
  const ctx={storage:{sql:{exec:(sql,...args)=>({toArray:()=>db.prepare(sql).all(...args)})}},
    waitUntil:p=>tasks.push(p)};
  const env={BILLING_ALERT_TO:'admin@example.invalid',GIFT_FROM:'sender@example.invalid',RESEND_KEY:'fixture',
    BILLING_ROLLOUT:'{"PLEAZYNG_PLAY":"gifts"}',PLEAZYNG_PLAY:JSON.stringify({client_email:'fixture',private_key:'fixture'})};
  const accounts=new Accounts(ctx,env);
  t.mock.method(globalThis,'fetch',async (_,init)=>{
    subjects.push(JSON.parse(init.body).subject);
    return new Response();
  });
  t.mock.method(accounts,'session',()=>({uid:'fixture-user'}));
  let status=503;
  t.mock.method(accounts,'billing',async()=>new Response(null,{status}));
  const call=()=>accounts.fetch(new Request('https://billing.invalid/account/v1/gift-order?store=play',{
    method:'POST',headers:{Authorization:'Bearer '+'a'.repeat(64)},body:'{}'}));
  for(let i=0;i<5;i++) assert.equal((await call()).status,503);
  status=200;
  for(let i=0;i<10;i++) assert.equal((await call()).status,200);
  db.exec('UPDATE billing_alerts SET since=0,sent=0');
  for(let i=0;i<9;i++) await call();
  assert.equal(subjects.length,2);
  await call();
  await Promise.all(tasks);
  assert.deepEqual(subjects.map(x=>x.split(' ').at(-1)),['unavailable','giftOrders','giftOrders']);
});
