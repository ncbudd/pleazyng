import test from 'node:test';
import assert from 'node:assert/strict';
import worker from './sandbox.mjs';
import { playResult, appleResult, Stores, digest } from './stores.mjs';

test('sandbox only accepts test cards and Apple Sandbox, production never does',()=>{
  const play = {purchaseStateContext:{purchaseState:'PURCHASED'},productLineItem:[{productId:'sku',
    productOfferDetails:{quantity:1,consumptionState:'CONSUMPTION_STATE_YET_TO_BE_CONSUMED'}}]};
  const card = {...play,testPurchaseContext:{fopType:'TEST'}};
  assert.ok(playResult(card,'sku',false,true).owned);
  assert.throws(()=>playResult(play,'sku',false,true));
  assert.throws(()=>playResult({...play,testPurchaseContext:{}},'sku',false,true));
  assert.throws(()=>playResult(card,'sku',false));
  const apple={bundleId:'app',productId:'sku',quantity:1,type:'Consumable',transactionId:'1234',
    inAppOwnershipType:'PURCHASED',environment:'Sandbox'};
  assert.ok(appleResult(apple,'app','sku',true,'1234',true).owned);
  assert.throws(()=>appleResult(apple,'app','sku',true,'1234'));
  assert.throws(()=>appleResult({...apple,environment:'Production'},'app','sku',true,'1234',true));
});
test('tester gate and sandbox email restriction',async()=>{
  const pass='a'.repeat(64);
  const env={TEST_HASH:digest(pass),PLEAZYNG_PLAY:JSON.stringify({private_key:'fixture',client_email:'fixture'}),
    BILLING_ROLLOUT:'{"PLEAZYNG_PLAY":"purchases"}'};
  const url='https://pleazyng-billing-test.snape.tech/account/v1/capabilities?store=play';
  const headers={'CF-Connecting-IP':'192.0.2.10','X-Billing-Test':pass};
  assert.equal((await worker.fetch(new Request(url),env)).status,404);
  assert.equal((await worker.fetch(new Request(url,{headers}),env)).status,200);
  assert.equal((await worker.fetch(new Request(url.replace('pleazyng-billing-test.snape.tech','billing.pleazyng.app'),{headers}),env)).status,404);
  await assert.rejects(new Stores({sandboxOnly:true,TEST_INBOX:'allowed@example.invalid'},'pleazyng')
    .send('test','other@example.invalid','unused'));
});
