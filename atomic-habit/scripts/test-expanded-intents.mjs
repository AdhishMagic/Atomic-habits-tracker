import assert from 'node:assert/strict';
import {clincIntentModel} from '../worker/expanded_intents.js';
import {clincIntentWeights} from '../worker/clinc_intent_weights.js';
const m=clincIntentModel(clincIntentWeights);
for(const [message,label] of [
 ['fine','fine'],['yes','ack'],['plan for the day','plan_day'],['what does my schedule look like','plan_day'],
 ['do i have any tasks left','list_tasks'],['can you tell me what is currently on my to do list','list_tasks'],
 ['tell me what day it is','date'],['say that again','repeat'],['please create task Write report',null],
 ['what is quantum physics',null],['i feel stressed',null],['I feel lonely today',null]
]) assert.equal(m.classify(message),label,message);
console.log('PASS: human-labelled CLINC intents, screenshot plans, paraphrases, acknowledgement, safe mood/command abstention.');
