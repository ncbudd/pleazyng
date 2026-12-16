import test from 'node:test';
import assert from 'node:assert/strict';
import { DatabaseSync } from 'node:sqlite';
import { verify, createPublicKey } from 'node:crypto';
import { Accounts } from './accounts.mjs';
import { Stores, digest, playResult, appleResult } from './stores.mjs';

const password = 'test passphrase with enough characters';
function setup(app='pleazyng') {
  const db = new DatabaseSync(':memory:');
  const storage = {sql:{exec(q,...args){return {toArray:()=>db.prepare(q).all(...args)};}},
    transactionSync(fn){db.exec('BEGIN');try{const result=fn();db.exec('COMMIT');return result;}catch(e){db.exec('ROLLBACK');throw e;}}};
  const server = new Accounts({storage},{[app.toUpperCase()+'_PLAY']:'{"qualified":true,"gifts":true}',GIFT_FROM:'test',RESEND_KEY:'fixture'});
  const base = 'https://billing.pleazyng.app/'+(app==='pipstead'?'pipstead/':'')+'account/v1/';
  return async (op,body={},token,status=200)=>{
    const get = op==='state';
    const res=await server.fetch(new Request(base+op+'?store=play&offline=1&device='+'a'.repeat(64),{
      method:get?'GET':'POST',headers:{Authorization:'Bearer '+token,'CF-Connecting-IP':'192.0.2.3'},
      body:get?undefined:JSON.stringify(body)}));
    assert.equal(res.status,status,op);
    return res.json();
  };
}

test('recovery, session invalidation, signed states and deletion',async()=>{
  const call=setup();
  const first=await call('register',{handle:'buyer1',password});
  await call('register',{handle:'buyer1',password},null,409);
  const second=await call('login',{handle:'buyer1',password});
  const {grant}=await call('state',{},first.token);
  const key=createPublicKey({format:'jwk',key:{kty:'OKP',crv:'Ed25519',x:grant.publicKey}});
  assert.ok(verify(null,Buffer.from(grant.payload,'base64url'),key,Buffer.from(grant.signature,'base64url')));
  assert.equal(JSON.parse(Buffer.from(grant.payload,'base64url')).owned,false);
  await call('revoke-sessions',{password,all:false},second.token);
  await call('state',{},first.token,401);
  const recovery={handle:'buyer1',password:password+'!',recoveryCode:first.recoveryCode};
  const reset=await call('recover',recovery);
  await call('recover',recovery,null,401);
  await call('state',{},second.token,401);
  await call('delete',{},reset.token);
  await call('state',{},reset.token,401);
});

test('separate apps, one owner, verified refund, durable gift retry and single redemption',async t=>{
  const call=setup(), other=setup('pipstead');
  const buyer=await call('register',{handle:'buyer1',password});
  const recipient=await call('register',{handle:'other1',password});
  await other('state',{},buyer.token,401);
  let owned=true, offline=false, delivered, consumed=false, mailAttempts=0;
  const order=await call('gift-order',{email:'recipient@example.org',confirm:'recipient@example.org'},buyer.token);
  t.mock.method(Stores.prototype,'check',async(store,proof,gift)=>{
    if (offline) throw Error('provider offline');
    return {owned,proof,order:gift?order.order:null,buyer:digest(buyer.accountId),consumed,consume:()=>{consumed=true;}};
  });
  t.mock.method(Stores.prototype,'send',async(_,email,code)=>{
    if (++mailAttempts===1) throw Error('temporary failure');
    assert.equal(email,'recipient@example.org');delivered=code;
  });
  const claim={store:'play',receipt:'personal-token'};
  await call('claim',claim,buyer.token);
  await call('claim',claim,recipient.token,409);
  assert.equal((await call('state',{},buyer.token)).owned,true);
  offline=true;await call('state',{},buyer.token,503);offline=false;
  const payment={receipt:'gift-token'};
  assert.ok((await call('gift-purchase',payment,buyer.token)).pending);
  assert.ok(consumed);
  assert.equal((await call('gift-status',{},buyer.token)).status,'fulfilled');
  await call('gift-purchase',payment,buyer.token);
  assert.equal(mailAttempts,2);
  await call('redeem',{code:delivered},buyer.token,409);
  await call('redeem',{code:delivered},recipient.token);
  await call('redeem',{code:delivered},recipient.token,409);
  assert.ok((await call('state',{},recipient.token)).owned);
  owned=false;
  assert.equal((await call('state',{},buyer.token)).owned,false);
  assert.equal((await call('state',{},recipient.token)).owned,false);
});

test('reject test, mismatched or revoked store products',()=>{
  const apple={bundleId:'app',environment:'Production',productId:'sku',quantity:1,
    type:'Non-Consumable',inAppOwnershipType:'PURCHASED',originalTransactionId:'1234'};
  assert.throws(()=>appleResult(apple,'other','sku',false,'1234'));
  assert.equal(appleResult({...apple,revocationDate:123},'app','sku',false,'1234').owned,false);
  const play={productLineItem:[{productId:'sku',productOfferDetails:{quantity:1,consumptionState:'CONSUMPTION_STATE_YET_TO_BE_CONSUMED'}}],purchaseStateContext:{purchaseState:'PURCHASED'}};
  assert.ok(playResult(play,'sku',false).owned);
  assert.throws(()=>playResult({...play,testPurchaseContext:{}},'sku',false));
  assert.throws(()=>playResult(play,'other',false));
});

test('account ingress bounds streamed requests with no Content-Length',async()=>{
  const {accountRoute} = await import('./accounts.mjs');
  const env={PIPSTEAD_PLAY:'{"qualified":true}',ACCOUNT_LIMIT:{limit:()=>({success:true})},
    ACCOUNTS:{idFromName:name=>name,get:name=>({fetch:async r=>Response.json({name,size:(await r.text()).length})})}};
  const post=body=>accountRoute(new Request('https://billing.pleazyng.app/pipstead/account/v1/login?store=play',{
    method:'POST',headers:{'Content-Type':'application/json','CF-Connecting-IP':'192.0.2.7'},body}),env);
  assert.deepEqual(await (await post('{}')).json(),{name:'pipstead',size:2});
  assert.equal((await post('x'.repeat(65537))).status,413);
});
