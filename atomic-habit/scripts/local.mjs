import {createServer} from 'node:http';
import {DatabaseSync} from 'node:sqlite';
import {mkdirSync,readdirSync,readFileSync} from 'node:fs';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import worker from '../worker/index.js';
// Local development convenience only. The listener is loopback-only; do not expose it to LAN or the internet.
const root=fileURLToPath(new URL('..',import.meta.url)), dir=join(root,'.local-data');
mkdirSync(dir,{recursive:true});
const d=new DatabaseSync(join(dir,'tracker.sqlite'));
d.exec('PRAGMA foreign_keys=ON; CREATE TABLE IF NOT EXISTS _local_migrations(name TEXT PRIMARY KEY);');
for(const name of readdirSync(join(root,'drizzle')).filter(n=>n.endsWith('.sql')).sort()){
 if(d.prepare('SELECT 1 FROM _local_migrations WHERE name=?').get(name))continue;
 d.exec('BEGIN');try{d.exec(readFileSync(join(root,'drizzle',name),'utf8').replaceAll('--> statement-breakpoint',''));d.prepare('INSERT INTO _local_migrations(name) VALUES(?)').run(name);d.exec('COMMIT');}catch(e){d.exec('ROLLBACK');throw e}
}
const DB={prepare(sql){return {bind(...params){const q=d.prepare(sql);return {all:async()=>({results:q.all(...params)}),first:async()=>q.get(...params),run:async()=>q.run(...params),_run:()=>q.run(...params)}}}},async batch(ops){d.exec('BEGIN');try{const result=ops.map(x=>x._run());d.exec('COMMIT');return result}catch(e){d.exec('ROLLBACK');throw e}}};
const port=Number(process.env.PORT||3000);
if(!Number.isInteger(port)||port<1024||port>65535)throw Error('Choose an unprivileged valid PORT.');
const owner='atomic-habit-local-user';
createServer(async(req,res)=>{
 try{
  if(!['127.0.0.1:'+port,'localhost:'+port].includes(req.headers.host)){res.writeHead(403);res.end('Use http://127.0.0.1:'+port);return}
  const chunks=[];let size=0;for await(const c of req){size+=c.length;if(size>40*1024*1024){res.writeHead(413);res.end('Too large');return}chunks.push(c)}
  const h=new Headers();for(const [k,v] of Object.entries(req.headers))if(v!==undefined&&!k.startsWith('oai-authenticated-'))h.set(k,Array.isArray(v)?v.join(','):v);
  h.set('oai-authenticated-user-id',owner);
  const response=await worker.fetch(new Request('http://'+req.headers.host+req.url,{method:req.method,headers:h,...(chunks.length?{body:Buffer.concat(chunks)}:{})}),{DB});
  res.writeHead(response.status,Object.fromEntries(response.headers));res.end(Buffer.from(await response.arrayBuffer()));
 }catch(e){console.error(e.message);res.writeHead(500);res.end('Local tracker request failed.')}
}).listen(port,'127.0.0.1',()=>console.log('Atomic Habit local project: http://127.0.0.1:'+port+' (data retained in .local-data/tracker.sqlite)'));
