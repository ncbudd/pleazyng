// Separate deployment. Never export this entry point from the live Worker.
import { Accounts as BaseAccounts, accountRoute } from './accounts.mjs';
import { claimPage } from './claim.mjs';
import { digest } from './stores.mjs';

function settings(env) {
  return {...env, sandboxOnly:true, SCORE_ROLLOUT:'disabled'};
}
export class SandboxAccounts extends BaseAccounts {
  constructor(ctx, env) { super(ctx, settings(env)); }
}
const stop = status => new Response(null,{status,headers:{'Cache-Control':'no-store'}});
export default {
  async fetch(request,env) {
    const {origin,pathname} = new URL(request.url);
    if (origin!=='https://pleazyng-billing-test.snape.tech') return stop(404);
    if (pathname==='/health' && request.method==='GET') return stop(204);
    if (pathname==='/gift/claim' && request.method==='GET') return claimPage();
    if (!pathname.startsWith('/account/v1/')) return stop(404);
    if (pathname!=='/account/v1/redeem') {
      const pass = request.headers.get('X-Billing-Test');
      if (!pass || !/^[a-f0-9]{64}$/.test(pass) || digest(pass)!==env.TEST_HASH) return stop(404);
    }
    try { return await accountRoute(request,settings(env)); }
    catch { return stop(503); }
  },
};
