import test from 'node:test';
import assert from 'node:assert/strict';
import {DatabaseSync} from 'node:sqlite';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import worker, {Sandbox} from './worker.mjs';

const PAGE = execFileSync('go', ['run','render.go'], {encoding:'utf8',cwd:import.meta.dirname});
const root = 'https://billing.pleazyng.app';
const page = '/paymentwall/lg/sandbox';
const callback = '/paymentwall/lg/pingback';
function setup() {
  const db = new DatabaseSync(':memory:');
  const sql = {exec(q,...args) {
    const rows = db.prepare(q).all(...args);
    return {one:()=>rows[0], toArray:()=>rows};
  }};
  const sandbox = new Sandbox({storage:{sql}});
  const limit = {limit:()=>({success:true})};
  const env = {PAGE, SECRET:'fixture',PROJECT:'testproject', IP_LIMIT:limit,PING_LIMIT:limit,
    SANDBOX:{idFromName:x=>x,get:()=>({fetch:(...args)=>sandbox.fetch(new Request(...args))})}};
  const get = (path, headers={}, body) => worker.fetch(new Request(root+path,{
    headers:{'CF-Connecting-IP':'192.0.2.1',...headers},method:body?'POST':'GET',body}),env);
  return {db,env,get};
}
const provider = {'CF-Connecting-IP':'216.127.71.2','Content-Type':'application/x-www-form-urlencoded'};
function signed(uid, options={}) {
  const fields = {uid,ref:'test123',type:'0',goodsid:'pleazyng',sign_version:'3',is_test:'1',...options};
  const base = Object.keys(fields).sort().map(k=>k+'='+fields[k]).join('');
  fields.sig = createHash('sha256').update(base+'fixture').digest('hex');
  return new URLSearchParams(fields).toString();
}

test('sandbox records only valid test deliveries, expires and rejects live payments',async()=>{
  const {get,db}=setup();
  const res=await get(page);
  assert.equal(res.status,200);
  const html=await res.text();
  assert.ok(html.includes('testproject') && !html.includes('fixture'));
  assert.ok(res.headers.get('Content-Security-Policy').includes(html.match(/nonce="(\w+)"/)[1]));
  const uid=html.match(/data-sandbox-uid="([a-f0-9]{32})"/)[1];
  const status=()=>get(page+'/status?uid='+uid);
  const form=signed(uid);
  assert.equal((await get(callback+'?'+form)).status,403);
  assert.equal((await get(callback+'?'+form+'&uid='+uid,provider)).status,400);
  assert.equal((await get(callback,provider,form.replace('test123','test124'))).status,403);
  assert.equal((await get(callback,provider,signed(uid,{is_test:''}))).status,503);
  assert.equal((await get(callback,provider,signed(uid,{type:'2'}))).status,200);
  assert.deepEqual(await (await status()).json(),{sandbox:true,delivered:false});
  assert.equal(await (await get(callback,provider,form)).text(),'OK');
  assert.equal(await (await get(callback+'?'+form,provider)).text(),'OK');
  assert.deepEqual(await (await status()).json(),{sandbox:true,delivered:true});
  db.exec('UPDATE sessions SET expiry=0');
  assert.equal((await status()).status,404);
  await get(page);
  assert.equal(db.prepare('SELECT COUNT(*) AS n FROM sessions').get().n,1);
});

test('fail closed on private routes, origin, configuration and quota errors',async()=>{
  const {get,env}=setup();
  assert.equal((await get('/health')).status,200);
  for (const path of ['/account/v1/gift','/account/v1/capabilities','/gift','/']) assert.equal((await get(path)).status,404);
  assert.equal((await get('/lg/paymentwall/entitlement')).status,503);
  assert.equal((await get(page+'/status')).status,400);
  assert.equal((await get(page,{Origin:'https://example.org'})).status,403);
  env.IP_LIMIT={limit:()=>({success:false})};
  assert.equal((await get(page)).status,429);
  env.SECRET='';
  assert.equal((await get(page)).status,503);
});

test('former Pipstead account paths stay closed here and only complete legacy gift fragments are forwarded', async () => {
  const { get } = setup();
  for (const action of ['capabilities', 'state', 'scores', 'redeem']) {
    const response = await get('/pipstead/account/v1/' + action + '?store=play', {},
      ['scores', 'redeem'].includes(action) ? '{}' : undefined);
    assert.equal(response.status, 404);
  }
  const page = await get('/gift/claim');
  assert.equal(page.headers.get('referrer-policy'), 'no-referrer');
  const script = (await page.text()).match(/<script nonce="[^"]+">([\s\S]+?)<\/script>/)[1];
  const { runInNewContext } = await import('node:vm');
  const token = 'a'.repeat(64);
  function follow(hash) {
    const links = [];
    const location = { hash, pathname:'/gift/claim', replace:url=>links.push(url) };
    const history = { replaceState(_state, _title, path) { assert.equal(path, '/gift/claim'); } };
    const document = { querySelector:()=>({}), getElementById:()=>({}) };
    runInNewContext(script,{location,history,document});
    return links;
  }
  assert.deepEqual(follow('#pipstead/'+token),['https://pipstead-billing.snape.tech/gift/claim#pipstead/'+token]);
  for (const hash of ['#pleazyng/'+token, '#pipstead/short', '#pipstead/'+token+'?extra=1', '']) {
    assert.deepEqual(follow(hash), []);
  }
});
