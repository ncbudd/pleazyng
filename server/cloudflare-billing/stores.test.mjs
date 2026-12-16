import test from 'node:test';
import assert from 'node:assert/strict';
import { hasStoreExtension, InvalidProof, Stores } from './stores.mjs';

test('Apple transaction signing extensions must match the specific role and location',()=>{
  const der = (tag,...items)=>{
    const body = Buffer.concat(items);
    return Buffer.concat([Buffer.from([tag,body.length]),body]);
  };
  const leaf = der(6,Buffer.from('2a864886f76364060b01','hex'));
  const issuer = der(6,Buffer.from('2a864886f76364060201','hex'));
  const cert = (oid,data)=>der(48,der(48,der(163,der(48,der(48,oid,der(4,data))))));
  assert.ok(hasStoreExtension(cert(leaf,issuer),false));
  assert.ok(hasStoreExtension(cert(issuer,leaf),true));
  assert.equal(hasStoreExtension(cert(issuer,leaf),false),false);
  assert.equal(hasStoreExtension(cert(leaf,issuer),true),false);
  assert.equal(hasStoreExtension(der(48,der(48,leaf)),false),false);
  assert.throws(()=>hasStoreExtension(cert(leaf,issuer).subarray(0,-1),false),InvalidProof);
});

test('provider requests use Workers manual redirects and reject 3xx responses', async t=>{
  const requests = t.mock.method(globalThis, 'fetch', async (url, init)=>{
    assert.equal(url,'https://api.resend.com/emails');
    assert.equal(init.redirect,'manual');
    return new Response(null,{status:307,headers:{Location:'https://example.invalid/'}});
  });
  const provider = new Stores({RESEND_KEY:'fixture',GIFT_FROM:'sender@example.invalid'},'pipstead');
  await assert.rejects(provider.send('fixture','recipient@example.invalid','fixture'), /Provider unavailable/);
  assert.equal(requests.mock.callCount(),1);
});
