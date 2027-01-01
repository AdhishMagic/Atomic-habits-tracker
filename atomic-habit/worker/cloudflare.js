// Standalone Cloudflare entry point. Never deploy index.js directly: it trusts a
// header supplied by the original hosting gateway. Only this adapter may mint it.
import tracker,{summary} from './index.js';

const SESSION='__Host-ah_session', CSRF='__Host-ah_form', OWNER='atomic-habit-cloudflare-owner-v1', TTL=7*86400;
const encoder=new TextEncoder();
const assets=new Set(['/manifest.webmanifest','/sw.js','/offline.html','/icon-192.png','/icon-512.png']);
const releases={android:'AtomicHabit-Android-Cloudflare-v1.6.apk',windows:'AtomicHabit-Windows-Cloudflare-Setup-x64.exe','windows-zip':'AtomicHabit-Windows-Cloudflare-x64.exe'};
const releaseBase='https://github.com/AdhishMagic/Atomic-habits-tracker/releases/download/v1.6.0-cloudflare/';
// Previews are not production downloads; use the Flutter branch's successful CI artifacts.
const previewBuilds='https://github.com/AdhishMagic/Atomic-habits-tracker/actions/workflows/flutter.yml?query=branch%3Aflutter-migration';

const keyPattern=/^[A-Za-z0-9_-]{43}$/;
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff','Referrer-Policy':'same-origin','X-Frame-Options':'DENY'};
const esc=s=>String(s).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
function response(message,status=200,extra={}){return new Response(message,{status,headers:{...headers,'Content-Type':'text/plain; charset=utf-8',...extra}})}
function json(error,status){return new Response(JSON.stringify({error}),{status,headers:{...headers,'Content-Type':'application/json; charset=utf-8'}})}
function redirect(path,cookie){return new Response(null,{status:303,headers:{...headers,Location:path,...(cookie?{'Set-Cookie':cookie}:{})}})}
const cookie=(value,seconds,name=SESSION)=>name+'='+value+'; Path=/; Secure; HttpOnly; SameSite=Strict; Max-Age='+seconds;
const b64=b=>btoa(String.fromCharCode(...new Uint8Array(b))).replace(/\+/g,'-').replace(/\//g,'_').replace(/=+$/,'');
const unb64=s=>Uint8Array.from(atob(s.replace(/-/g,'+').replace(/_/g,'/')+'='.repeat((4-s.length%4)%4)),x=>x.charCodeAt(0));
async function hkey(secret){return crypto.subtle.importKey('raw',unb64(secret),{name:'HMAC',hash:'SHA-256'},false,['sign','verify'])}
const context=(origin,value)=>encoder.encode('atomic-habit-session-v1\0'+origin+'\0'+value);
async function tokenHash(value){return b64(await crypto.subtle.digest('SHA-256',encoder.encode(value)))}
async function issue(DB,secret,origin,revision){
 const body='v1.'+(Math.floor(Date.now()/1000)+TTL)+'.'+b64(crypto.getRandomValues(new Uint8Array(16)));
 const value=body+'.'+b64(await crypto.subtle.sign('HMAC',await hkey(secret),context(origin,body+'\0'+revision)));
 await DB.batch([DB.prepare('DELETE FROM standalone_sessions WHERE expires_at<=?').bind(Math.floor(Date.now()/1000)),DB.prepare('INSERT INTO standalone_sessions(token_hash,revision,expires_at) VALUES(?,?,?)').bind(await tokenHash(value),revision,Math.floor(Date.now()/1000)+TTL)]);
 return value;
}
async function valid(req,DB,secret,origin,revision){
 const found=(req.headers.get('Cookie')||'').split(';').map(x=>x.trim()).filter(x=>x.startsWith(SESSION+'='));
 if(found.length!==1)return false;
 const value=found[0].slice(SESSION.length+1),m=value.match(/^(v1\.([0-9]{10})\.[A-Za-z0-9_-]{22})\.([A-Za-z0-9_-]{43})$/);
 if(!m)return false;
 const expiry=Number(m[2]),now=Math.floor(Date.now()/1000);
 if(expiry<=now||expiry>now+TTL)return false;
 try{
  if(!await crypto.subtle.verify('HMAC',await hkey(secret),unb64(m[3]),context(origin,m[1]+'\0'+revision)))return false;
  return !!await DB.prepare('SELECT 1 FROM standalone_sessions WHERE token_hash=? AND revision=? AND expires_at>?').bind(await tokenHash(value),revision,now).first();
 }catch{return false}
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
 if(!req.body||Number(req.headers.get('Content-Length')||0)>4096)return null;
 const reader=req.body.getReader(),bytes=new Uint8Array(4096);let size=0;
 try{for(;;){const {done,value}=await reader.read();if(done)break;if(size+value.length>4096){await reader.cancel();return null}bytes.set(value,size);size+=value.length}}finally{reader.releaseLock()}
 return new URLSearchParams(new TextDecoder().decode(bytes.subarray(0,size)));
}
const canonicalEmail=s=>String(s||'').trim().toLowerCase();
const goodEmail=s=>s.length<=254&&/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(s);
const randomToken=()=>b64(crypto.getRandomValues(new Uint8Array(32)));
const singleCookie=(req,name)=>{
 const found=(req.headers.get('Cookie')||'').split(';').map(s=>s.trim()).filter(s=>s.startsWith(name+'='));
 return found.length===1?found[0].slice(name.length+1):'';
};
function formAllowed(req,url,form){
 // Modern browsers normally send the same-origin Origin. Older WebViews or
 // privacy settings may send null: the host-only unpredictable double-submit
 // token still binds the POST to the legitimate form.
 const o=req.headers.get('Origin'),site=req.headers.get('Sec-Fetch-Site');
 const token=singleCookie(req,CSRF);
 return !!form&&site!=='cross-site'&&site!=='same-site'&&(!o||o==='null'||o===url.origin)&&
  keyPattern.test(token)&&form.get('csrf')===token;
}
async function passwordMaterial(secret,password,salt){
 // Server-side secret pepper limits offline guessing when only D1 is exposed.
 const pepper=await crypto.subtle.sign('HMAC',await hkey(secret),encoder.encode('atomic-habit-password-v1\0'+password));
 const material=await crypto.subtle.importKey('raw',pepper,'PBKDF2',false,['deriveBits']);
 return new Uint8Array(await crypto.subtle.deriveBits({name:'PBKDF2',salt:unb64(salt),iterations:100000,hash:'SHA-256'},material,256));
}
async function verifyPassword(secret,password,owner){
 if(!owner||typeof password!=='string'||password.length<12||password.length>128)return false;
 const found=await passwordMaterial(secret,password,owner.salt);
 // WebCrypto verify avoids string equality for the secret verifier.
 const proof=encoder.encode('atomic-habit-password-check');
 const h=await crypto.subtle.importKey('raw',found,{name:'HMAC',hash:'SHA-256'},false,['sign']);
 const expected=await crypto.subtle.importKey('raw',unb64(owner.verifier),{name:'HMAC',hash:'SHA-256'},false,['verify']);
 return crypto.subtle.verify('HMAC',expected,await crypto.subtle.sign('HMAC',h,proof),proof);
}
async function throttle(DB,kind){
 const now=Math.floor(Date.now()/1000),cutoff=now-600;
 // An atomic fixed-size database counter works even across isolates.
 const row=await DB.prepare("INSERT INTO standalone_auth_attempts(kind,window_start,attempts) VALUES (?, ?, 1) ON CONFLICT(kind) DO UPDATE SET window_start=CASE WHEN window_start<=? THEN excluded.window_start ELSE window_start END, attempts=CASE WHEN window_start<=? THEN 1 ELSE attempts+1 END WHERE window_start<=? OR attempts<10 RETURNING attempts").bind(kind,now,cutoff,cutoff,cutoff).first();
 return !!row;
}
async function ownerRecord(DB){return DB.prepare('SELECT email,salt,verifier,revision FROM standalone_owner WHERE id=1').bind().first()}
// Native clients use revocable bearer sessions, not browser cookies or forged
// Origin/Sites identity headers. The recovery secret and owner revision bind
// sessions to the same account while keeping browser authentication unchanged.
const nativePrefix='/api/native/v1';
const nativeContext=(origin,value)=>encoder.encode('atomic-habit-native-v1\0'+origin+'\0'+value);
const nativeHash=async(secret,origin,token)=>b64(await crypto.subtle.sign('HMAC',await hkey(secret),nativeContext(origin,token)));
const nativeToken=req=>{const m=(req.headers.get('Authorization')||'').match(/^Bearer (n1\.[A-Za-z0-9_-]{43})$/);return m&&b64(unb64(m[1].slice(3)))===m[1].slice(3)?m[1]:null};
function nativeJson(data,status=200){return new Response(JSON.stringify(data),{status,headers:{...headers,'Content-Type':'application/json; charset=utf-8'}})}
async function nativeBody(req){
 if(!/^application\/json(?:;|$)/i.test(req.headers.get('Content-Type')||'')||!req.body||Number(req.headers.get('Content-Length')||0)>4096)return null;
 const reader=req.body.getReader(),buffer=new Uint8Array(4096);let size=0;
 try{for(;;){const {done,value}=await reader.read();if(done)break;if(size+value.length>4096){await reader.cancel();return null}buffer.set(value,size);size+=value.length}
  const parsed=JSON.parse(new TextDecoder().decode(buffer.subarray(0,size)));return parsed&&typeof parsed==='object'&&!Array.isArray(parsed)?parsed:null
 }catch{return null}finally{reader.releaseLock()}
}
async function nativeApi(req,env,url,secret,owner){
 // A browser request must continue through the cookie/CSRF path. No CORS or
 // cookies are accepted here; native authentication never creates web cookies.
 if(req.headers.has('Origin')||req.headers.has('Cookie')||req.headers.has('Sec-Fetch-Site'))return json('Native client required.',403);
 const DB=env.DB,path=url.pathname.slice(nativePrefix.length),now=Math.floor(Date.now()/1000);
 if(path==='/login'){
  if(req.method!=='POST')return json('Method not allowed.',405);
  const body=await nativeBody(req);
  if(!body||typeof body.email!=='string'||typeof body.password!=='string'||body.email.length>254||body.password.length>128)return json('Invalid login body.',400);
  if(!await throttle(DB,'login'))return json('Too many attempts. Try again in 10 minutes.',429);
  if(!owner||canonicalEmail(body.email)!==owner.email||!await verifyPassword(secret,body.password,owner))return json('Incorrect email or password.',401);
  const token='n1.'+randomToken(),expiry=now+TTL;
  await DB.batch([DB.prepare('DELETE FROM standalone_sessions WHERE expires_at<=?').bind(now),DB.prepare('INSERT INTO standalone_sessions(token_hash,revision,expires_at) VALUES(?,?,?)').bind(await nativeHash(secret,url.origin,token),owner.revision,expiry),DB.prepare('DELETE FROM standalone_auth_attempts WHERE kind=?').bind('login')]);
  return nativeJson({access_token:token,token_type:'Bearer',expires_at:expiry});
 }
 const token=nativeToken(req);
 if(!owner||!token)return json('Sign in required.',401);
 const hash=await nativeHash(secret,url.origin,token);
 if(!await DB.prepare('SELECT 1 FROM standalone_sessions WHERE token_hash=? AND revision=? AND expires_at>?').bind(hash,owner.revision,now).first())return json('Sign in required.',401);
 if(path==='/logout'){
  if(req.method!=='POST')return json('Method not allowed.',405);
  await DB.prepare('DELETE FROM standalone_sessions WHERE token_hash=?').bind(hash).run();
  return nativeJson({signed_out:true});
 }
 // Only existing tracker API routes are forwarded, never login/recovery pages,
 // downloads, gateway internals, connector routes or any arbitrary destination.
 if(!path.startsWith('/tracker/'))return json('Not found.',404);
 const route='/api/'+path.slice('/tracker/'.length);
 if(!/^\/api\/(?:state|tasks(?:\/[^/]+(?:\/(?:history|subtasks|restore|checkin))?)?|projects(?:\/[^/]+)?|subtasks\/[^/]+|checkin|coach\/(?:name|profile|preferences)|research|archive\/(?:status|export|confirm)|analytics\/export|import\/(?:preview|apply)|recovery\/purge)$/.test(route))return json('Not found.',404);
 const target=new URL(url);target.pathname=route;
 const clean=new Headers(req.headers);clean.delete('Authorization');
 // Explicitly remove every incoming gateway identity even for native requests.
 for(const name of [...clean.keys()])if(name.toLowerCase().startsWith('oai-'))clean.delete(name);
 const args={method:req.method,headers:clean,...(['GET','HEAD'].includes(req.method)?{}:{body:req.body,duplex:'half'})};
 const result=await tracker.fetch(privateRequest(new Request(target,args)),env);
 return new Response(result.body,{status:result.status,headers:{...Object.fromEntries(result.headers),...headers}});
}
function loginPage(next,mode='login',error='',status=200){
 const token=randomToken(),logout=mode==='logout',setup=mode==='setup';
 const title=logout?'Sign out':setup?'Set up your account':'Spidey Tracker';
 const controls=logout?'':(setup?'<label for="key">Recovery access key</label><input id="key" type="password" name="key" autocomplete="off" required maxlength="43">':'')+
 '<label for="email">Email</label><input id="email" type="email" name="email" autocomplete="username" required maxlength="254" placeholder="you@example.com"><label for="password">Password</label><input id="password" type="password" name="password" autocomplete="'+(setup?'new-password':'current-password')+'" required minlength="12" maxlength="128">'+(setup?'<label for="confirm">Confirm password</label><input id="confirm" type="password" name="confirm" autocomplete="new-password" required minlength="12" maxlength="128">':'');
 const page='<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="theme-color" content="#10192d"><title>'+title+(title==='Spidey Tracker'?'':' | Spidey Tracker')+'</title><style>html{color-scheme:dark}*{box-sizing:border-box}body{margin:0;min-height:100vh;min-height:100dvh;display:grid;place-items:center;background:radial-gradient(ellipse at top,#39213e,#080f1e 65%);color:#f0f4ff;font:16px system-ui;padding:18px}main{width:min(100%,420px);background:#142139;border:1px solid #3b5376;padding:26px;border-radius:18px;box-shadow:0 20px 60px #0005}img{width:60px;height:60px;border-radius:14px}h1{margin:12px 0 5px}p{color:#a6b7d2;line-height:1.4}label{display:block;margin:18px 0 6px;font-weight:650;font-size:14px}input,button,a{font:inherit}input{width:100%;padding:13px;background:#080f1e;color:#f0f4ff;border:1px solid #678ab9;border-radius:9px}button{background:#c92c4a;color:white;border:1px solid #f25b77;padding:13px 18px;border-radius:9px;width:100%;margin-top:15px;font-weight:700}.toggle{width:auto;margin:6px 0 0;padding:4px 8px;background:transparent;border:0;color:#a7c7ff;font-size:14px}a{color:#a7c7ff}.error{color:#ff9ead}button:focus-visible,input:focus-visible,a:focus-visible{outline:2px solid #b6d8ff;outline-offset:3px}</style></head><body><main><img src="/icon-192.png" alt=""><h1>'+title+'</h1><p>'+(logout?'End this session on this device?':setup?'Use your recovery key to set or reset your password. Choose at least 12 characters.':'Private workspace')+'</p>'+(error?'<p class="error" role="alert">'+esc(error)+'</p>':'')+'<form method="post" action="/'+mode+'"><input type="hidden" name="next" value="'+esc(next)+'"><input type="hidden" name="csrf" value="'+token+'">'+controls.replace(/(<input id="(?:key|password|confirm)"[^>]*>)/g,'$1<button class="toggle" type="button" aria-pressed="false">Show password</button>')+'<button class="submit">'+(logout?'Sign out':setup?'Save account and sign in':'Sign in')+'</button></form><p><a href="'+(logout?'/':setup?'/login?next='+encodeURIComponent(next):'/setup?next='+encodeURIComponent(next))+'">'+(logout?'Cancel':setup?'Back to sign in':'Set up / reset password')+'</a></p></main><script nonce="'+token+'">document.querySelectorAll(".toggle").forEach(b=>b.onclick=()=>{const i=b.previousElementSibling;i.type=i.type==="password"?"text":"password";b.textContent=i.type==="text"?"Hide password":"Show password";b.setAttribute("aria-pressed",String(i.type==="text"))});const s=document.querySelector(".submit"),label=s.textContent;document.querySelector("form").onsubmit=()=>{s.disabled=true;s.textContent="Please wait…"};window.addEventListener("pageshow",()=>{s.disabled=false;s.textContent=label});</script></body></html>';
 return new Response(page,{status,headers:{...headers,'Set-Cookie':cookie(token,600,CSRF),'Content-Type':'text/html; charset=utf-8','Content-Security-Policy':"default-src 'none'; style-src 'unsafe-inline'; script-src 'nonce-"+token+"'; img-src 'self'; form-action 'self'; base-uri 'none'; frame-ancestors 'none'"}});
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
 const staging=env.TRACKER_STAGE==='staging';
 if(req.method==='GET'&&assets.has(path))return tracker.fetch(req,env);
 // Fail closed until the owner installs a canonical randomly generated secret.
 const secret=typeof env.TRACKER_ACCESS_KEY==='string'?env.TRACKER_ACCESS_KEY.trim():'';
 if(!secret)return response('Private tracker setup required. Owner access key is not configured.',503);
 if(!keyPattern.test(secret)||b64(unb64(secret))!==secret)return response('Private tracker setup required. Owner access key format is invalid.',503);
 if(url.protocol!=='https:')return response('HTTPS required.',403);
 if(!env.DB)return json('Database binding not configured.',503);
 let owner;
 try{owner=await ownerRecord(env.DB)}catch{return response('Private login is being initialized. Try again shortly.',503)}
 // Separate scoped secret; cannot authenticate as the owner or mutate data.
 // Unconfigured summary integration remains unavailable.
 if(path==='/api/service/v1/summary'){
  if(req.method!=='GET')return json('Method not allowed.',405);
  const service=typeof env.TRACKER_SUMMARY_KEY==='string'?env.TRACKER_SUMMARY_KEY.trim():'';
  if(!service||!keyPattern.test(service)||b64(unb64(service))!==service||service===secret)return json('Summary integration unavailable.',503);
  if(!owner||req.headers.has('Origin')||req.headers.has('Cookie'))return json('Unauthorized.',401);
  const match=(req.headers.get('Authorization')||'').match(/^Bearer ([A-Za-z0-9_-]{43})$/);
  if(!match||!await verifyKey(match[1],service))return json('Unauthorized.',401);
  return nativeJson(await summary(env.DB,OWNER));
 }
 if(path===nativePrefix||path.startsWith(nativePrefix+'/'))return nativeApi(req,env,url,secret,owner);
 if(path==='/login'||path==='/setup'){
  const mode=path.slice(1);
  if(req.method==='GET')return loginPage(nextPath(url.searchParams.get('next'),url.origin),mode==='login'&&!owner?'setup':mode);
  if(req.method!=='POST')return response('Method not allowed.',405);
  const form=await smallForm(req),next=nextPath(form?.get('next'),url.origin);
  if(!formAllowed(req,url,form))return loginPage(next,mode,'Session expired. Please try again.',403);
  if(!await throttle(env.DB,mode))return loginPage(next,mode,'Too many attempts. Try again in 10 minutes.',429);
  const email=canonicalEmail(form.get('email')),password=form.get('password')||'';
  if(mode==='setup'){
   if(!await verifyKey(form.get('key')||'',secret))return loginPage(next,mode,'Incorrect recovery key.',401);
   if(!goodEmail(email)||password.length<12||password.length>128||password!==form.get('confirm'))return loginPage(next,mode,'Enter a valid email and matching passwords of 12–128 characters.',400);
   const salt=randomToken(),verifier=b64(await passwordMaterial(secret,password,salt)),revision=randomToken();
   await env.DB.prepare('INSERT INTO standalone_owner(id,email,salt,verifier,revision) VALUES(1,?,?,?,?) ON CONFLICT(id) DO UPDATE SET email=excluded.email,salt=excluded.salt,verifier=excluded.verifier,revision=excluded.revision').bind(email,salt,verifier,revision).run();
   await env.DB.prepare('DELETE FROM standalone_auth_attempts WHERE kind=?').bind(mode).run();
   return redirect(next,cookie(await issue(env.DB,secret,url.origin,revision),TTL));
  }
  if(!owner||email!==owner.email||!await verifyPassword(secret,password,owner))return loginPage(next,mode,'Incorrect email or password.',401);
  await env.DB.prepare('DELETE FROM standalone_auth_attempts WHERE kind=?').bind(mode).run();
  return redirect(next,cookie(await issue(env.DB,secret,url.origin,owner.revision),TTL));
 }
 const signedIn=!!owner&&await valid(req,env.DB,secret,url.origin,owner.revision);
 if(!signedIn){
  if(path==='/'||path==='/repair')return req.method==='GET'?redirect('/login?next='+encodeURIComponent(path+url.search)):response('Sign in required.',401);
  return json('Sign in required.',401);
 }
 if(path==='/logout'){
  if(req.method==='GET')return loginPage('/','logout');
  if(req.method==='POST'){
   if(!formAllowed(req,url,await smallForm(req)))return loginPage('/','logout','Session expired. Please try again.',403);
   await env.DB.prepare('DELETE FROM standalone_sessions WHERE token_hash=?').bind(await tokenHash(singleCookie(req,SESSION))).run();
   return redirect('/login',cookie('',0));
  }
  return response('Method not allowed.',405);
 }
 if(!['GET','HEAD'].includes(req.method)&&!sameOrigin(req,url))return json('Request origin rejected.',403);
 // The original site's connector and installer seed endpoint are not exposed
 // by this deployment. Native builds need to be retargeted to this new origin.
 if(path==='/mcp'||path.startsWith('/internal/'))return response('Not available on standalone deployment.',404);
 if(path.startsWith('/downloads/')){
  const file=releases[path.slice('/downloads/'.length)];
  return file&&['GET','HEAD'].includes(req.method)?redirect(staging?previewBuilds:releaseBase+file):response('Download not found.',404);
 }
 if(!env.DB)return json('Database binding not configured.',503);
 const result=await tracker.fetch(privateRequest(req),env);
 if(path==='/'&&req.method==='GET'&&result.ok&&result.headers.get('Content-Type')?.includes('text/html')){
  let html=await result.text();
  if(staging){
   html=html.replace(/ download="AtomicHabit-[^"]+"/g,'').replace(/primary\.download='AtomicHabit-[^']+';/g,"primary.removeAttribute('download');");
   html=html.replaceAll('Android APK','Android Preview').replaceAll('Windows Setup','Windows Preview').replaceAll('Windows app','Windows Preview').replaceAll('Windows portable ZIP','Windows Preview ZIP').replaceAll('Portable ZIP','Preview ZIP').replaceAll('Android 8+ · v1.5 · signed APK','Flutter CI · debug-signed APK').replaceAll('Windows 10/11 x64 · v1.1 installer','Flutter CI · Windows x64').replaceAll('Installer and portable app','Flutter CI · installer and portable ZIP').replaceAll('Personal builds: Android signed; Windows unsigned. Install only if you trust the files.','Staging test builds only. Open the latest successful Flutter run and download its artifact.');
  }else html=html.replaceAll('AtomicHabit-Android-v1.5.apk',releases.android).replaceAll('AtomicHabit-Windows-v1.1-Setup-x64.exe',releases.windows).replaceAll('AtomicHabit-Windows-v1.1.zip',releases['windows-zip']).replaceAll('Portable ZIP','Portable EXE').replaceAll('Windows portable ZIP','Windows portable EXE').replaceAll('Installer and portable app','Windows x64 · standalone').replaceAll('v1.5 · signed APK','v1.6 · signed APK').replaceAll('v1.1 installer','v1.6 installer');
  html=html.replace('</head>','<style>.cf-account{margin:12px 0 0;border-top:1px solid var(--line);padding-top:12px}.cf-account a{color:var(--ink);font-weight:650;text-decoration:none}</style></head>');
  html=html.replace('<div class="modal settings-modal">','<div class="modal settings-modal"><div class="cf-account"><a href="/logout">Sign out</a></div>');
  return new Response(html,{status:result.status,headers:{...Object.fromEntries(result.headers),...headers}});
 }
 return result;
}};
