import assert from 'node:assert/strict';
import worker from '../worker/index.js';
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
const map=new Map();
const BUCKET={async head(k){return map.get(k)||null},async get(k){return map.get(k)||null},async put(k,b,o){map.set(k,{size:b.byteLength,body:b,customMetadata:o.customMetadata,httpMetadata:o.httpMetadata})}};
const env={BUCKET};
const list={android:'AtomicHabit-Android-v1.5.apk',windows:'AtomicHabit-Windows-v1.1-Setup-x64.exe','windows-zip':'AtomicHabit-Windows-v1.1.zip'};
const folder=process.argv[2]||'../native-build/deliver';
for(const [id,name] of Object.entries(list)){
 const file=readFileSync(folder+'/'+name);
 const missing=await worker.fetch(new Request('https://example.com/downloads/'+id),env);assert.equal(missing.status,503);
 const bad=await worker.fetch(new Request('https://example.com/internal/release-seed/'+id,{method:'PUT',body:new Uint8Array([1,2])}),env);assert.equal(bad.status,400);
 const seed=await worker.fetch(new Request('https://example.com/internal/release-seed/'+id,{method:'PUT',body:file}),env);assert.equal(seed.status,200);assert.equal((await seed.json()).ok,true);
 const down=await worker.fetch(new Request('https://example.com/downloads/'+id),env);assert.equal(down.status,200);assert.equal(down.headers.get('Content-Disposition'),'attachment; filename="'+name+'"');
 const bytes=Buffer.from(await down.arrayBuffer());assert.ok(bytes.equals(file));assert.equal(down.headers.get('X-Release-SHA256'),createHash('sha256').update(file).digest('hex'));
 const head=await worker.fetch(new Request('https://example.com/downloads/'+id,{method:'HEAD'}),env);assert.equal(head.status,200);assert.equal(head.headers.get('Content-Length'),String(file.length));
}
const doc=await worker.fetch(new Request('https://example.com/',{headers:{'oai-authenticated-user-id':'preview'}}),env);assert.match(await doc.text(),/href="\/downloads\/android"/);
console.log('PASS: APK, Windows EXE and ZIP bytes match direct attachments; checksum validation and one-click links.');
const {downloadPlatform}=await import('../worker/index.js');
assert.equal(downloadPlatform({userAgent:'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36',platform:'Linux armv8l'}),'android');
assert.equal(downloadPlatform({userAgentData:{platform:'Android'},userAgent:'Mozilla/5.0 (X11; Linux x86_64)'}),'android');
assert.equal(downloadPlatform({userAgent:'Mozilla/5.0 (Windows NT 10.0; Win64; x64)',platform:'Win32'}),'windows');
assert.equal(downloadPlatform({userAgentData:{platform:'Windows'}}),'windows');
assert.equal(downloadPlatform({userAgent:'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)'}),'other');
assert.equal(downloadPlatform({platform:'MacIntel',maxTouchPoints:5}),'other');
assert.equal(downloadPlatform({userAgent:'Mozilla/5.0 (X11; Linux x86_64)'}),'other');
console.log('PASS: Android and Windows platform selection, unsupported platform fallback.');
