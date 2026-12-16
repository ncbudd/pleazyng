// The link fragment never enters a request URL or referrer.
export function claimPage() {
  return new Response(`<!doctype html><html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Claim lifetime access</title>
<style>body{font:1.1rem/1.5 system-ui;max-width:32rem;margin:6vh auto;padding:1rem;background:#122027;color:#fafafa}label,input,button{display:block}input,button,select{padding:.65rem;font:inherit;max-width:90%;margin:.5rem 0 1rem}button{background:#a4eed9;border:0;border-radius:.5rem}output{overflow-wrap:anywhere}</style>
<h1>Claim lifetime access</h1><p id="info"></p>
<form hidden><label>Store <select><option value="apple">Apple App Store</option><option value="play">Google Play</option></select></label>
<label>Account name <input required pattern="[a-zA-Z0-9][a-zA-Z0-9._\\-]{3,39}" autocomplete="username"></label>
<label>Passphrase (at least 14 characters) <input required type="password" minlength="14" maxlength="256" autocomplete="current-password"></label>
<button value="login">Sign in and claim</button><button value="register">Create account and claim</button></form>
<output aria-live="polite"></output><p id="recovery"></p>
<script>
const match=/^#(pleazyng|pipstead)\\/([0-9a-f]{64})$/.exec(location.hash);
const form=document.querySelector('form'),out=document.querySelector('output');
if(!match)out.textContent='Open the complete link from your gift email.';
else{
 const app=match[1],url=(app==='pipstead'?'/pipstead':'')+'/account/v1/';
 document.getElementById('info').textContent='Use your own '+(app==='pipstead'?'Pipstead':'Pleazyng')+' account. Save your account name and passphrase.';
 form.hidden=false;
 form.onsubmit=async e=>{
  e.preventDefault();const op=e.submitter.value,store=form.querySelector('select').value;
  const [handle,password]=form.querySelectorAll('input');
  const call=(path,body,token)=>fetch(url+path+'?store='+store,{method:'POST',redirect:'error',credentials:'omit',headers:{'Content-Type':'application/json',...(token?{Authorization:'Bearer '+token}:{})},body:JSON.stringify(body)});
  form.hidden=true;out.textContent='Checking your gift…';
  let token;
  try{
   const auth=await call(op,{handle:handle.value,password:password.value});
   if(!auth.ok)throw Error('Check your account details and store, then try again.');
   const data=await auth.json();token=data.token;
   if(data.recoveryCode)document.getElementById('recovery').textContent='Save this single-use recovery code privately: '+data.recoveryCode;
   const result=await call('redeem',{code:match[2]},token);
   if(!result.ok)throw Error('Gift not claimed. Check the link and sign in again, or contact support.');
   history.replaceState(null,'',location.pathname);
   out.textContent='Gift claimed. Sign in to the app with this account.';
  }catch(error){form.hidden=false;out.textContent=error.message;}
  finally{password.value='';if(token)await call('logout',{},token).catch(()=>{});}
 };
}
</script></html>`,{headers:{'Content-Type':'text/html;charset=utf-8','Cache-Control':'no-store',
    'Referrer-Policy':'no-referrer','X-Content-Type-Options':'nosniff',
    'Content-Security-Policy':"default-src 'none'; connect-src 'self'; frame-ancestors 'none'; form-action 'none'; base-uri 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'"}});
}
