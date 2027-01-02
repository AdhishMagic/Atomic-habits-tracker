import {rm,mkdir,copyFile,cp,readFile,writeFile} from 'node:fs/promises';
import {fileURLToPath} from 'node:url';
import {join} from 'node:path';
const root=fileURLToPath(new URL('..',import.meta.url)),dist=join(root,'dist');
await rm(dist,{recursive:true,force:true});await mkdir(join(dist,'server'),{recursive:true});await mkdir(join(dist,'.openai'),{recursive:true});
// Keep the Sites export a self-contained ESM file while Cloudflare bundles
// the same modules from source. No runtime network/model asset fetch.
const source=await readFile(join(root,'worker','index.js'),'utf8');
const weights=(await readFile(join(root,'worker','emotion_weights.js'),'utf8')).replace('export const emotionWeights','const emotionWeights');
const human=(await readFile(join(root,'worker','human_emotion_weights.js'),'utf8')).replace('export const humanEmotionWeights','const humanEmotionWeights');
const emotional=(await readFile(join(root,'worker','emotional_coach.js'),'utf8')).replace('export function emotionalCoach','function emotionalCoach');
const chat=(await readFile(join(root,'worker','chat_intents.js'),'utf8')).replace('export function chatIntentModel','function chatIntentModel');
const chatWeights=(await readFile(join(root,'worker','chat_intent_weights.js'),'utf8')).replace('export const chatIntentWeights','const chatIntentWeights');
const clinc=(await readFile(join(root,'worker','expanded_intents.js'),'utf8')).replace('export function clincIntentModel','function clincIntentModel');
const clincWeights=(await readFile(join(root,'worker','clinc_intent_weights.js'),'utf8')).replace('export const clincIntentWeights','const clincIntentWeights');
const bundled=source.replace("import {emotionWeights} from './emotion_weights.js';",()=>weights).replace("import {humanEmotionWeights} from './human_emotion_weights.js';",()=>human).replace("import {emotionalCoach} from './emotional_coach.js';",()=>emotional).replace("import {chatIntentModel} from './chat_intents.js';",()=>chat).replace("import {chatIntentWeights} from './chat_intent_weights.js';",()=>chatWeights).replace("import {clincIntentModel} from './expanded_intents.js';",()=>clinc).replace("import {clincIntentWeights} from './clinc_intent_weights.js';",()=>clincWeights);
await writeFile(join(dist,'server','index.js'),bundled);await copyFile(join(root,'.openai','hosting.json'),join(dist,'.openai','hosting.json'));await cp(join(root,'drizzle'),join(dist,'drizzle'),{recursive:true});console.log('Built '+dist);
