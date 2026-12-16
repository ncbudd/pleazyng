// Sandbox only. There is deliberately no ownership or account mutation API.
import { accountRoute } from './accounts.mjs';
import { claimPage } from './claim.mjs';
export { Accounts } from './accounts.mjs';
import { Buffer } from 'node:buffer';
import { createHash, timingSafeEqual, randomBytes } from 'node:crypto';

const origin = 'https://billing.pleazyng.app';
const page = '/paymentwall/lg/sandbox';
const callback = '/paymentwall/lg/pingback';
const uidPattern = /^[0-9a-f]{32}$/;
const minute = 60000;

function reply(status, text = '', headers = {}) {
  return new Response(text, {status, headers: {
    'Cache-Control': 'no-store',
    'Strict-Transport-Security': 'max-age=31536000',
    'X-Content-Type-Options': 'nosniff',
    'Referrer-Policy': 'no-referrer',
    ...headers,
  }});
}

function checkout(env, uid) {
  const nonce = randomBytes(18).toString('hex');
  const vendor = 'https://api.paymentwall.com https://*.paymentwall.com';
  const csp = [
    "default-src 'none'", "base-uri 'none'", "object-src 'none'", "frame-ancestors 'none'",
    "script-src 'nonce-" + nonce + "' 'unsafe-eval' https://api.paymentwall.com",
    "connect-src 'self' " + vendor, "img-src data: " + vendor,
    "style-src 'nonce-" + nonce + "' " + vendor, "style-src-attr 'unsafe-inline'",
    'frame-src ' + vendor, 'form-action ' + vendor, 'font-src data: ' + vendor,
  ].join('; ');
  const html = env.PAGE.replaceAll('__UID__', uid).replaceAll('__NONCE__', nonce)
    .replace('__PROJECT__', env.PROJECT);
  return reply(200, html, {
    'Content-Type': 'text/html; charset=utf-8', 'Content-Security-Policy': csp,
    'X-Frame-Options': 'DENY', 'Permissions-Policy': 'camera=(), microphone=(), geolocation=()',
  });
}

async function readForm(request, url) {
  let raw = url.search.slice(1);
  if (request.method === 'POST') {
    if (url.search || !request.body ||
        request.headers.get('Content-Type')?.split(';')[0].trim().toLowerCase() !== 'application/x-www-form-urlencoded') return;
    const decoder = new TextDecoder('utf-8', {fatal:true});
    let size = 0;
    for await (const chunk of request.body) {
      size += chunk.length;
      if (size > 16384) return;
      raw += decoder.decode(chunk, {stream:true});
    }
    raw += decoder.decode();
  }
  if (raw.length > 16384 || raw.includes(';')) return;
  const fields = new Map();
  for (const piece of raw.split('&')) {
    const [name, ...parts] = piece.replaceAll('+', ' ').split('=');
    const key = decodeURIComponent(name);
    const value = decodeURIComponent(parts.join('='));
    if (!/^[\x21-\x7e]{1,128}$/.test(key) || fields.has(key) || Buffer.byteLength(value) > 1024) return;
    fields.set(key, value);
  }
  if (fields.size >= 6 && fields.size <= 64) return fields;
}

async function pingback(request, url, env, state) {
  const fields = await readForm(request, url).catch(() => null);
  if (!fields) return reply(400);
  const sig = fields.get('sig');
  if (fields.get('sign_version') !== '3' || !/^[a-f0-9]{64}$/i.test(sig)) return reply(403);
  const hash = createHash('sha256');
  for (const key of [...fields.keys()].sort()) {
    if (key !== 'sig' && key !== 'sign') hash.update(key + '=' + fields.get(key));
  }
  if (!timingSafeEqual(hash.update(env.SECRET).digest(), Buffer.from(sig, 'hex'))) return reply(403);
  const uid = fields.get('uid');
  const type = fields.get('type');
  if (!uidPattern.test(uid) || !/^[a-zA-Z0-9]{1,128}$/.test(fields.get('ref') ?? '') ||
      fields.get('goodsid') !== 'pleazyng' || !/^[+-]?\d+$/.test(type) ||
      !Number.isSafeInteger(Number(type))) return reply(400);
  if (!fields.get('is_test')) return reply(503);
  if (fields.get('is_test') !== '1') return reply(400);
  if ([0, 201].includes(Number(type))) {
    const response = await state('deliver', uid);
    if (!response.ok) return reply(503);
  }
  return reply(200, 'OK');
}

async function route(request, env) {
  const url = new URL(request.url);
  const path = url.pathname;
  const method = request.method;
  if (url.origin !== origin) return reply(404);
  if (path === '/gift/claim' && method === 'GET') return claimPage();
  if (path.startsWith('/account/v1/') || path.startsWith('/pipstead/account/v1/')) return accountRoute(request,env);
  if (path === '/health' && ['GET','HEAD'].includes(method)) return reply(200, 'ok');
  if ((path === '/lg/paymentwall/entitlement' && method === 'GET') ||
      (['/lg/paymentwall/identity','/lg/paymentwall/checkout'].includes(path) && method === 'POST') ||
      (/^\/lg\/paymentwall\/checkout\/[0-9a-f]+$/.test(path) && method === 'GET')) return reply(503);
  if (![page, page + '/status', callback].includes(path) ||
      (method !== 'GET' && !(path === callback && method === 'POST'))) return reply(404);
  if (!env.SECRET || !env.PROJECT || !/^[a-zA-Z0-9_-]{1,128}$/.test(env.PROJECT)) return reply(503);
  const ip = request.headers.get('CF-Connecting-IP');
  if (!ip) return reply(403);
  const state = (action, uid) => env.SANDBOX.get(env.SANDBOX.idFromName('sandbox-v1'))
    .fetch('https://internal/' + action, {method:'POST', body:uid});
  if (path === callback) {
    if (!/^216\.127\.71\.\d{1,3}$/.test(ip)) return reply(403);
    if (!(await env.PING_LIMIT.limit({key:'callback'})).success) return reply(429);
    return pingback(request, url, env, state);
  }
  if (request.headers.has('Origin') && request.headers.get('Origin') !== origin) return reply(403);
  if (!(await env.IP_LIMIT.limit({key:ip})).success) return reply(429);
  if (path === page) {
    const uid = randomBytes(16).toString('hex');
    return (await state('create', uid)).ok ? checkout(env, uid) : reply(503);
  }
  const uid = url.searchParams.get('uid');
  if (!uidPattern.test(uid)) return reply(400);
  return state('status', uid);
}

export default {
  async fetch(request, env) {
    try { return await route(request, env); }
    catch { return reply(503); }
  },
};

export class Sandbox {
  constructor(ctx) {
    this.sql = ctx.storage.sql;
    this.sql.exec('CREATE TABLE IF NOT EXISTS sessions(uid TEXT PRIMARY KEY, expiry INTEGER, delivered INTEGER DEFAULT 0)');
    this.sql.exec('CREATE INDEX IF NOT EXISTS expiry ON sessions(expiry)');
  }

  async fetch(request) {
    const uid = await request.text();
    if (!uidPattern.test(uid)) return reply(400);
    const now = Date.now();
    const sql = this.sql;
    switch (new URL(request.url).pathname) {
      case '/create':
        sql.exec('DELETE FROM sessions WHERE expiry <= ?', now);
        if (sql.exec('SELECT COUNT(*) AS n FROM sessions').one().n >= 2000) return reply(503);
        sql.exec('INSERT INTO sessions(uid,expiry) VALUES (?,?)', uid, now + 10 * minute);
        return reply(200);
      case '/deliver':
        sql.exec('UPDATE sessions SET delivered=1 WHERE uid=? AND expiry>? AND delivered=0', uid, now);
        return reply(200);
      case '/status': {
        const row = sql.exec('SELECT delivered FROM sessions WHERE uid=? AND expiry>?', uid, now).toArray()[0];
        if (!row) return reply(404);
        return reply(200, JSON.stringify({sandbox:true, delivered:!!row.delivered}), {'Content-Type':'application/json'});
      }
      default: return reply(404);
    }
  }
}
