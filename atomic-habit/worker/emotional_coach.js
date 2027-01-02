// Self-contained; serialized into the web client. The trained weights are
// supplied by the Worker, and private messages are classified locally.
export function emotionalCoach(model, initialMood='okay') {
 const stop=new Set(model.stop);
 let feeling=['rough','hard'].includes(initialMood)?'stressed':initialMood==='great'?'happy':'neutral';
 let remaining=feeling==='neutral'?0:2, turn=0, speed=0, invited=false, seenInput=false, seeded=false;
 function seedMood(mood){if(seeded||seenInput)return;seeded=true;feeling=['rough','hard'].includes(mood)?'stressed':mood==='great'?'happy':'neutral';remaining=feeling==='neutral'?0:2}
 function safetyConcern(text){return /^\s*i\s+(?:want to|am going to|plan to|might|will)\s+(?:kill myself|end my life|hurt myself|die)\b/i.test(text)}
 const safetyReply='I’m concerned about your safety. If you might hurt yourself now, please contact local emergency services or someone nearby you trust. Are you safe right now?';
 function classify(input) {
  const s=String(input||'').toLowerCase().replaceAll('’',"'");
  if(/^(?:(?:please|can you|could you)\s+)?(?:create|add|new|schedule|reschedule|delete|remove|restore|complete|finish|start|rename|list|show|search|research|look up|explain|tell me about|what is|what are|how to|remember|set|update|mark|read|move|call me|remind me)\b/.test(s.trim()))return null;
  if(/\b(?:not|never|no longer)\s+(?:sad|happy|angry|tired|stressed|anxious|worried|frustrated|overwhelmed|excited|confused|lonely|exhausted)\b/.test(s))return null;
  const words=s.replaceAll("'",'').match(/[a-z]+/g)||[];
  const personal=/\b(?:i|im|my|me|myself|feel|feeling)\b/.test(s.replaceAll("'",''));
  const shortDisclosure=words.length<=3&&/\b(?:happy|sad|tired|stressed|overwhelmed|angry|frustrated|excited|lonely|exhausted|confused|calm|rough day|not okay|feeling down|burned out|burnt out|not sure|too much)\b/.test(s);
  if(!personal&&!shortDisclosure)return null;
  const features=new Set([...words.filter(w=>!stop.has(w)),...words.slice(1).map((w,i)=>words[i]+'_'+w).filter(w=>w.split('_').some(x=>!stop.has(x)))]);
  const scores=model.labels.map(()=>0);let matched=0;
  for(const f of features) if(Object.hasOwn(model.weights,f)){matched++;model.weights[f].forEach((x,i)=>scores[i]+=x)}
  if(!matched)return null;
  const sorted=scores.map((_,i)=>i).sort((a,b)=>scores[b]-scores[a]);
  return scores[sorted[0]]-scores[sorted[1]]<.45?null:model.labels[sorted[0]];
 }
 function observe(text){seenInput=true;const state=classify(text);if(state){feeling=state;remaining=state==='neutral'?0:3}else if(remaining>0&&--remaining===0){feeling='neutral';invited=false}return state}
 function paceRequest(input){const s=String(input||'').toLowerCase().trim().replace(/[.!?]+$/,'');
  if(/^(?:please\s+)?(?:talk|speak|say it)(?: to me)?\s+(?:more\s+)?(?:slowly|slower)$|^(?:slow down|you.re talking too fast|too fast)$/.test(s)){speed=-.055;return 'Of course. I’ll slow down and leave a little more time between thoughts.'}
  if(/^(?:please\s+)?(?:talk|speak|say it)(?: to me)?\s+(?:more\s+)?(?:quickly|faster)$|^(?:speed up|too slow)$/.test(s)){speed=.05;return 'Sure. I’ll keep it a little quicker and clear.'}
  if(/^(?:normal speed|speak normally|talk normally|reset speech speed)$/.test(s)){speed=0;return 'Back to a natural pace.'}return null
 }
 function style(){const [rate,pitch,pause,listenPause]=({happy:[.52,1.06,180,4],sad:[.43,.96,380,6],stressed:[.44,.98,360,6],frustrated:[.45,.98,300,5],tired:[.43,.97,400,6],unsure:[.46,1,300,5],neutral:[.49,1,220,4]})[feeling];return {rate:Math.min(.59,Math.max(.36,rate+speed))*2,pitch,pause,listenPause}}
 function reasonAck(){return ({sad:'That sounds difficult. Thanks for telling me.',stressed:'That sounds like a lot to juggle. One step at a time.',tired:'That makes sense. Rest matters too.',frustrated:'That sounds frustrating. Let’s be fair to yourself.'})[feeling]||'Thanks for telling me. Let’s take one small step.'}
 function reply(input,stated){
  const s=String(input||'').toLowerCase().trim().replace(/[.!?]+$/,'');
  if(/^(?:thanks|thank you|thank you so much)$/.test(s)){invited=false;return 'Anytime. What would help you most right now?'}
  if(/^(?:how are you|whats up|what.s up|hey buddy|hey friend)$/.test(s))return 'Hey! I’m here and ready to help. How has your day been?';
  if(/^(?:just listen|let me vent|i just want to talk|listen to me)$/.test(s)){invited=true;remaining=Math.max(remaining,3);return 'Go ahead. Take your time. What’s on your mind?'}
  if(stated&&stated!=='neutral'){
   invited=true;const v=(turn++)%2;
   return ({
    happy:['That’s worth celebrating! What went well today?','I’m glad to hear that. What helped make today a good day?'],
    sad:['That sounds hard. You don’t have to fix everything right now. Want to tell me what happened?','Thanks for trusting me with that. Would you rather talk about it, or take a little breathing room?'],
    stressed:['Sounds like you have a lot on your mind. What’s weighing on you most right now?','Let’s slow things down. What is the one thing making today feel difficult?'],
    frustrated:['That sounds frustrating. What part has been the hardest?','I hear you. Would it help to talk through what happened or work out a different approach?'],
    tired:['Sounds like you’ve had a long day. Would a short break help, or do you want to make the next task smaller?','Let’s go easy for a moment. What would help you recharge?'],
    unsure:['It’s okay not to have it figured out yet. Which part feels unclear?','Let’s take it one decision at a time. What are you choosing between?']
   })[stated][v];
  }
  if(stated==='neutral'){invited=false;return 'Glad to hear you’re doing okay. What would you like to focus on next?'}
  if(invited&&remaining>0&&s.length<=180&&!/^(?:yes|no|cancel|confirm|stop|what|how|why|when|who|which|please|create|add|new|schedule|reschedule|delete|remove|restore|complete|finish|start|rename|list|show|search|research|look up|explain|remember|set|update|mark|read|move|call|remind|motivate|encourage)\b/.test(s)){
   invited=false;
   if(feeling!=='happy'&&/\b(?:work|office|manager|deadline|deadlines|project)\b/.test(s))return 'Work sounds like part of what’s on your mind. Is it the workload, the deadline, or something else?';
   if(feeling!=='happy'&&/\b(?:exam|interview|study|studies)\b/.test(s))return 'That can be a lot to carry. Which part of preparing feels hardest?';
   return feeling==='happy'?'Nice! What helped you make that happen?':'Thanks for telling me. Would you like me to simply listen, or help you pick one practical next step?'
  }
  return null
 }
 return {classify,observe,paceRequest,style,reply,reasonAck,seedMood,safetyConcern,safetyReply,feeling:()=>feeling}
}
