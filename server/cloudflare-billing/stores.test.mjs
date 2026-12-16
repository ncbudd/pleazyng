import test from 'node:test';
import assert from 'node:assert/strict';
import { hasStoreExtension, InvalidProof } from './stores.mjs';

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
