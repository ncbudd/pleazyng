import { randomBytes } from 'node:crypto';

// Never ask for credentials on a page opened from email.
export function claimPage() {
  const nonce = randomBytes(24).toString('base64');
  const headers = {
    'Content-Type':'text/html; charset=utf-8', 'Cache-Control':'no-store',
    'Referrer-Policy':'no-referrer', 'X-Content-Type-Options':'nosniff',
    'X-Frame-Options':'DENY', 'Cross-Origin-Opener-Policy':'same-origin',
    'Strict-Transport-Security':'max-age=31536000',
    'Content-Security-Policy':"default-src 'none'; connect-src 'self'; frame-ancestors 'none'; form-action 'none'; base-uri 'none'; script-src 'nonce-"+nonce+"'; style-src 'nonce-"+nonce+"'",
  };
  return new Response(`<!doctype html><html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Claim lifetime access</title>
<style nonce="${nonce}">
body{font:1.1rem/1.55 system-ui;max-width:32rem;margin:8vh auto;padding:1rem;background:#122027;color:#fafafa}
label,input,button{display:block}input,button{padding:.65rem;font:inherit;max-width:90%;margin:.5rem 0 1rem}
button{background:#a4eed9;border:0;border-radius:.5rem}
</style>
<h1>Claim lifetime access</h1><p id="info"></p>
<form hidden autocomplete="off"><label>Gift pairing code
<input required autocapitalize="none" spellcheck="false" autocomplete="off" maxlength="38"></label>
<button>Claim my gift</button></form>
<output aria-live="polite"></output>
<noscript>Enable JavaScript to claim your gift.</noscript>
<script nonce="${nonce}">
// Old email links carry the claim only in the fragment. Hand them to the new origin.
if (/^#pipstead\\/[0-9a-f]{64}$/.test(location.hash)) {
  location.replace('https://pipstead-billing.snape.tech/gift/claim'+location.hash);
}
const match=/^#(pleazyng)\\/([0-9a-f]{64})$/.exec(location.hash);
history.replaceState(null,'',location.pathname);
const form=document.querySelector('form'), out=document.querySelector('output');
if(!match)out.textContent='Open the complete link from your gift email.';
else {
  const prefix='';
  document.getElementById('info').textContent='Sign in or create an account in '+'Pleazyng'+
    '. Open Lifetime access, then your account, and choose the gift pairing code. It expires in 10 minutes. Never enter a password or recovery code here.';
  form.hidden=false;
  form.onsubmit=async event=>{
    event.preventDefault();
    const input=form.querySelector('input');
    const pair=/^(play|apple)\\.([0-9a-f]{32})$/.exec(input.value.trim());
    input.value='';
    if(!pair){out.textContent='Use the gift pairing code shown in the app.';return;}
    form.hidden=true;
    try {
      const response=await fetch(prefix+'/account/v1/redeem?store='+pair[1],{
        method:'POST',redirect:'error',credentials:'omit',headers:{'Content-Type':'application/json'},
        body:JSON.stringify({code:match[2],pair:pair[2]})
      });
      if(!response.ok || (await response.json()).claimed!==true)throw Error();
      out.textContent='Gift claimed. Refresh lifetime access in the app.';
    }catch{
      form.hidden=false;
      out.textContent='Could not confirm the gift. Check your access in the app before requesting a new pairing code.';
    }
  };
}
</script></html>`,{headers});
}
