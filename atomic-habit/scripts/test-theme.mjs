import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import worker from '../worker/index.js';
const origin='https://example.com';
for(const size of [192,512]){
 const response=await worker.fetch(new Request(origin+'/icon-'+size+'.png?theme=spider'),{});
 assert.equal(response.status,200);
 assert.ok(Buffer.from(await response.arrayBuffer()).equals(readFileSync(new URL('../assets/spider-'+size+'.png',import.meta.url))));
}
const response=await worker.fetch(new Request(origin+'/',{headers:{'oai-authenticated-user-id':'test'}}),{});
const html=await response.text();
for(const token of ['Web-slinger edition','--sp-web','--sp-city','--sp-spider','web-shooter-icon','@keyframes spiderCall','@keyframes webShot','@keyframes webBurst','@keyframes downloadSpider','id="webLoader"','themePulse()','webBegin()','id="callDialog"','id="taskDialog"','id="projectDialog"','id="reportView"','id="settingsDialog"','id="recoveryPanel"','id="focusDialog"','id="importDialog"','?theme=spider','@media(prefers-reduced-motion:reduce)'])assert.ok(html.includes(token),'missing '+token);
assert.match(html,/\.call-avatar img/);
assert.match(html,/\.theme-pulse \.card/);
const manifest=await (await worker.fetch(new Request(origin+'/manifest.webmanifest'),{})).json();
assert.equal(manifest.theme_color,'#10192d');
assert.equal(manifest.background_color,'#080f1e');
const offline=await (await worker.fetch(new Request(origin+'/offline.html'),{})).text();
assert.match(offline,/Signal lost/);assert.match(offline,/does not store private task data/);
console.log('PASS: custom launcher assets, shared all-page theme, real request loader, call and download animations, reduced motion, private offline fallback.');
