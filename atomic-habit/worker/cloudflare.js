// Standalone Cloudflare entry point. Never deploy index.js directly: it trusts a
// header supplied by the original hosting gateway. Only this adapter may mint it.
import tracker from './index.js';

const SESSION='__Host-ah_session', OWNER='atomic-habit-cloudflare-owner-v1', TTL=7*86400;
const encoder=new TextEncoder();
const assets=new Set(['/manifest.webmanifest','/sw.js','/offline.html','/icon-192.png','/icon-512.png']);
const keyPattern=/^[A-Za-z0-9_-]{43}$/;
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff','Referrer-Policy':'no-referrer','X-Frame-Options':'DENY'};
const esc=s=>String(s).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
function response(message,status=200,extra={}){return new Response(message,{status,headers:{...headers,'Content-Type':'text/plain; charset=utf-8',...extra}})}
function json(error,status){return new Response(JSON.stringify({error}),{status,headers:{...headers,'Content-Type':'application/json; charset=utf-8'}})}
function redirect(path,cookie){return new Response(null,{status:303,headers:{...headers,Location:path,...(cookie?{'Set-Cookie':cookie}:{})}})}
const cookie=(value,seconds)=>SESSION+'='+value+'; Path=/; Secure; HttpOnly; SameSite=Strict; Max-Age='+seconds;
const b64=b=>btoa(String.fromCharCode(...new Uint8Array(b))).replace(/\+/g,'-').replace(/\//g,'_').replace(/=+$/,'');
const unb64=s=>Uint8Array.from(atob(s.replace(/-/g,'+').replace(/_/g,'/')+'='.repeat((4-s.length%4)%4)),x=>x.charCodeAt(0));
async function hkey(secret){return crypto.subtle.importKey('raw',unb64(secret),{name:'HMAC',hash:'SHA-256'},false,['sign','verify'])}
const context=(origin,value)=>encoder.encode('atomic-habit-session-v1\0'+origin+'\0'+value);
async function issue(secret,origin){
 const body='v1.'+(Math.floor(Date.now()/1000)+TTL)+'.'+b64(crypto.getRandomValues(new Uint8Array(16)));
 return body+'.'+b64(await crypto.subtle.sign('HMAC',await hkey(secret),context(origin,body)));
}
async function valid(req,secret,origin){
 const found=(req.headers.get('Cookie')||'').split(';').map(x=>x.trim()).filter(x=>x.startsWith(SESSION+'='));
 if(found.length!==1)return false;
 const value=found[0].slice(SESSION.length+1),m=value.match(/^(v1\.([0-9]{10})\.[A-Za-z0-9_-]{22})\.([A-Za-z0-9_-]{43})$/);
 if(!m)return false;
 const expiry=Number(m[2]),now=Math.floor(Date.now()/1000);
 if(expiry<=now||expiry>now+TTL)return false;
 try{return await crypto.subtle.verify('HMAC',await hkey(secret),unb64(m[3]),context(origin,m[1]))}catch{return false}
}
async function verifyKey(given,secret){
 // Both credentials must be canonical, high-entropy 32-byte base64url strings.
 if(!keyPattern.test(given)||b64(unb64(given))!==given)return false;
 // Compare keyed digests using WebCrypto's verification primitive.
 const expected=await crypto.subtle.sign('HMAC',await hkey(secret),encoder.encode('atomic-habit-login-v1'));
 return crypto.subtle.verify('HMAC',await hkey(given),expected,encoder.encode('atomic-habit-login-v1'));
}
function nextPath(value,origin){
 try{const u=new URL(value||'/',origin);if(u.origin!==origin||!['/','/repair'].includes(u.pathname))return '/';return u.pathname+u.search}catch{return '/'}
}
function sameOrigin(req,url){return req.headers.get('Origin')===url.origin&&req.headers.get('Sec-Fetch-Site')!=='cross-site'}
async function smallForm(req){
 if(!/^application\/x-www-form-urlencoded(?:;|$)/i.test(req.headers.get('Content-Type')||''))return null;
 if(!req.body||Number(req.headers.get('Content-Length')||0)>1024)return null;
 const reader=req.body.getReader(),bytes=new Uint8Array(1024);let size=0;
 try{for(;;){const {done,value}=await reader.read();if(done)break;if(size+value.length>1024){await reader.cancel();return null}bytes.set(value,size);size+=value.length}}finally{reader.releaseLock()}
 return new URLSearchParams(new TextDecoder().decode(bytes.subarray(0,size)));
}
function loginPage(next,error='',status=200,logout=false){
 const title=logout?'Sign out':'Atomic Habit';
 const page='<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="theme-color" content="#10192d"><title>'+title+'</title><style>html{color-scheme:dark}*{box-sizing:border-box}body{margin:0;min-height:100vh;display:grid;place-items:center;background:#080f1e;color:#f0f4ff;font:16px system-ui;padding:18px}main{width:min(100%,420px);background:#142139;border:1px solid #3b5376;padding:26px;border-radius:18px}img{width:60px;height:60px;border-radius:14px}h1{margin:12px 0 5px}p{color:#a6b7d2;line-height:1.4}label{display:block;margin:18px 0 6px;font-weight:650}input,button,a{font:inherit}input{width:100%;padding:13px;background:#080f1e;color:#f0f4ff;border:1px solid #678ab9;border-radius:9px}button{background:#c92c4a;color:white;border:1px solid #f25b77;padding:13px 18px;border-radius:9px;width:100%;margin-top:15px;font-weight:700}a{color:#a7c7ff}.error{color:#ff9ead}</style></head><body><main><img src="/icon-192.png" alt=""><h1>'+title+'</h1>'+(logout?'<p>End this session on this device?</p><form method="post" action="/logout"><button>Sign out</button></form><p><a href="/">Cancel</a></p>':'<p>Private workspace</p>'+(error?'<p class="error" role="alert">'+esc(error)+'</p>':'')+'<form method="post" action="/login"><input type="hidden" name="next" value="'+esc(next)+'"><label for="key">Access key</label><input id="key" type="password" name="key" autocomplete="current-password" required maxlength="43"><button>Sign in</button></form>')+'</main></body></html>';
 return new Response(page,{status,headers:{...headers,'Content-Type':'text/html; charset=utf-8','Content-Security-Policy':"default-src 'none'; style-src 'unsafe-inline'; img-src 'self'; form-action 'self'; base-uri 'none'; frame-ancestors 'none'"}});
}
function privateRequest(request){
 const clean=new Headers(request.headers);
 // Inbound client header values can never select an owner or invoke the original
 // Sites gateway. This process supplies the stable owner only after authentication.
 for(const name of [...clean.keys()])if(name.toLowerCase().startsWith('oai-'))clean.delete(name);
 clean.set('oai-authenticated-user-id',OWNER);
 return new Request(request,{headers:clean});
}
export default {async fetch(req,env){
 const url=new URL(req.url),path=url.pathname;
 if(req.method==='GET'&&assets.has(path))return tracker.fetch(req,env);
 // Fail closed until the owner installs a canonical randomly generated secret.
 const secret=typeof env.TRACKER_ACCESS_KEY==='string'?env.TRACKER_ACCESS_KEY.trim():'';
 if(!secret)return response('Private tracker setup required. Owner access key is not configured.',503);
 if(!keyPattern.test(secret)||b64(unb64(secret))!==secret)return response('Private tracker setup required. Owner access key format is invalid.',503);
 if(url.protocol!=='https:')return response('HTTPS required.',403);
 if(path==='/login'){
  if(req.method==='GET')return loginPage(nextPath(url.searchParams.get('next'),url.origin));
  if(req.method!=='POST')return response('Method not allowed.',405);
  if(!sameOrigin(req,url))return response('Request origin rejected.',403);
  const form=await smallForm(req);const next=nextPath(form?.get('next'),url.origin);
  if(!form||!await verifyKey(form.get('key')||'',secret))return loginPage(next,'Incorrect access key.',401);
  return redirect(next,cookie(await issue(secret,url.origin),TTL));
 }
 const signedIn=await valid(req,secret,url.origin);
 if(!signedIn){
  if(path==='/'||path==='/repair')return req.method==='GET'?redirect('/login?next='+encodeURIComponent(path+url.search)):response('Sign in required.',401);
  return json('Sign in required.',401);
 }
 if(!['GET','HEAD'].includes(req.method)&&!sameOrigin(req,url))return json('Request origin rejected.',403);
 if(path==='/logout'){
  if(req.method==='GET')return loginPage('/', '',200,true);
  if(req.method==='POST')return redirect('/login',cookie('',0));
  return response('Method not allowed.',405);
 }
 // The original site's connector and installer seed endpoint are not exposed
 // by this deployment. Native builds need to be retargeted to this new origin.
 if(path==='/mcp'||path.startsWith('/internal/'))return response('Not available on standalone deployment.',404);
 if(path.startsWith('/downloads/'))return response('Native installers for this deployment have not been published yet.',503);
 if(!env.DB)return json('Database binding not configured.',503);
 const result=await tracker.fetch(privateRequest(req),env);
 if(path==='/'&&req.method==='GET'&&result.ok&&result.headers.get('Content-Type')?.includes('text/html')){
  let html=await result.text();
  html=html.replace('</head>','<style>#downloadGroup{display:none!important}.cf-account{margin:12px 0 0;border-top:1px solid var(--line);padding-top:12px}.cf-account a{color:var(--ink);font-weight:650;text-decoration:none}</style></head>');
  html=html.replace('<div class="modal settings-modal">','<div class="modal settings-modal"><div class="cf-account"><a href="/logout">Sign out</a></div>');
  return new Response(html,{status:result.status,headers:{...Object.fromEntries(result.headers),...headers}});
 }
 return result;
}};
