import {spawn} from 'node:child_process';
import {mkdtemp,rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join,dirname,basename,resolve} from 'node:path';
const dir=await mkdtemp(join(tmpdir(),'atomic-edge-'));
const p=spawn('C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe',['--headless','--disable-gpu','--no-first-run','--no-default-browser-check','--remote-debugging-port=0','--user-data-dir='+dir,'about:blank'],{windowsHide:true});
let ws;
try{
 const port=await new Promise((resolve,reject)=>{let buf='';const timer=setTimeout(()=>reject(Error('Edge startup timed out')),15000);p.stderr.on('data',b=>{buf+=b;const m=buf.match(/DevTools listening on ws:\/\/127\.0\.0\.1:(\d+)/);if(m){clearTimeout(timer);resolve(m[1])}});p.on('exit',c=>reject(Error('Edge exited '+c)))});
 const tab=await (await fetch('http://127.0.0.1:'+port+'/json/new?about:blank',{method:'PUT'})).json();
 ws=new WebSocket(tab.webSocketDebuggerUrl);
 await new Promise((r,j)=>{ws.onopen=r;ws.onerror=j});
 let id=0;const pending=new Map();
 ws.onmessage=e=>{const m=JSON.parse(e.data);if(m.id&&pending.has(m.id)){const [r,j]=pending.get(m.id);pending.delete(m.id);m.error?j(Error(m.error.message)):r(m.result)}};
 const call=(method,params={})=>new Promise((r,j)=>{const n=++id;pending.set(n,[r,j]);ws.send(JSON.stringify({id:n,method,params}))});
 const evaluate=async expression=>(await call('Runtime.evaluate',{expression,returnByValue:true})).result.value;
 for(const [width,height] of [[360,800],[768,1024],[1440,900]]){
  await call('Emulation.setDeviceMetricsOverride',{width,height,deviceScaleFactor:1,mobile:width<500});
  await call('Page.navigate',{url:'https://atomic-habit-tracker.balaadhish-cbe.workers.dev/login'});
  for(let i=0;i<40;i++){await new Promise(r=>setTimeout(r,250));if(await evaluate('!!document.querySelector("input[name=password]")'))break}
  const result=await evaluate('JSON.stringify((()=>{const b=document.querySelector("#password + .toggle"),i=document.querySelector("input[name=password]");if(!i)return {title:document.title,body:document.body.innerText.slice(0,80)};if(b)b.click();return {width:innerWidth,scroll:document.documentElement.scrollWidth,email:!!document.querySelector("input[type=email]"),toggle:i.type,button:!!document.querySelector(".submit")}})())');
  console.log(width,result);
  const x=JSON.parse(result);if(!x.email||x.toggle!=='text'||!x.button||x.scroll>x.width)process.exitCode=1;
 }
}finally{ws?.close();p.kill();await new Promise(r=>setTimeout(r,500));if(dirname(resolve(dir))===resolve(tmpdir())&&basename(dir).startsWith('atomic-edge-'))await rm(dir,{recursive:true,force:true,maxRetries:3,retryDelay:200}).catch(()=>{})}
