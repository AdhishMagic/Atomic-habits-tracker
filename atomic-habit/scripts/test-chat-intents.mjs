import assert from 'node:assert/strict';
import fs from 'node:fs';
import {chatIntentModel} from '../worker/chat_intents.js';
import {chatIntentWeights} from '../worker/chat_intent_weights.js';
const m=chatIntentModel(chatIntentWeights);
const d=JSON.parse(fs.readFileSync(new URL('../../coach-training/chat_intents.json',import.meta.url),'utf8'));
let n=0;
for(const [label,phrases] of Object.entries(d.testing))for(const phrase of phrases){n++;assert.equal(m.classify(phrase)||'neutral',label,phrase)}
assert.equal(m.classify('are you hearing?'),'hearing');
assert.match(m.reply('hearing',{fromVoice:false,micEnabled:false}),/got your text/);
assert.match(m.reply('hearing',{fromVoice:true}),/received your voice message/);
assert.equal(m.classify('create task Read'),null);
console.log('PASS: '+n+' conversational intent regression messages, truthful voice-status replies, task command guard.');
