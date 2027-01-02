// Self-contained: serialized with the trained coefficients into the web client.
// All user text and session context stay in the client; no AI API is queried.
export function emotionalCoach(model, initialMood='okay') {
 const stop=new Set(model.stop);
 const action=/^(?:(?:please|can you|could you|would you)\s+)?(?:create|add|new|schedule|reschedule|delete|remove|restore|complete|finish|start|rename|list|show|search|research|look up|explain|tell me about|what is|what are|how to|remember|set|update|mark|read|move|call me|remind me)\b/i;
 const negated=/\b(?:not|never|no longer)\s+(?:sad|happy|angry|tired|stressed|anxious|worried|frustrated|overwhelmed|excited|confused|lonely|exhausted)\b/;
 const explicit=/\b(?:happy|proud|excited|joyful|thrilled|cheerful|sad|lonely|hurt|miserable|down|grieving|heartbroken|stressed|overwhelmed|anxious|nervous|worried|angry|annoyed|frustrated|irritated|fed up|tired|exhausted|drained|sleepy|worn out|burned out|burnt out|no energy|confused|unsure|uncertain|not sure|okay|alright|fine|calm|relaxed|rough day|bad day|need a rest|too much|can.t decide|cannot choose|where to begin|don.t know what to do|ready|doing fine)\b/;
 const wordsOf=text=>String(text||'').toLowerCase().replaceAll('’',"'").replaceAll("'",'').match(/[a-z]+/g)||[];
 let feeling=['rough','hard'].includes(initialMood)?'stressed':initialMood==='great'?'happy':'neutral';
 let remaining=feeling==='neutral'?0:2,turn=0,speed=0,invited=false,seenInput=false,seeded=false,listenOnly=false,askedLast=false,topic=null;
 const recent=[];
 function seedMood(mood){if(seeded||seenInput)return;seeded=true;feeling=['rough','hard'].includes(mood)?'stressed':mood==='great'?'happy':'neutral';remaining=feeling==='neutral'?0:2}
 function safetyConcern(text){return /^\s*i\s+(?:want to|am going to|plan to|might|will)\s+(?:kill myself|end my life|hurt myself|die)\b/i.test(text)}
 const safetyReply='I’m concerned about your safety. If you might hurt yourself now, please contact local emergency services or someone nearby you trust. Are you safe right now?';
 function humanClassify(input){
  const m=model.human;if(!m)return null;
  const words=wordsOf(input);
  const features=new Set([...words,...words.slice(1).map((w,i)=>words[i]+'_'+w)]);
  for(const word of words){if(word.length<4)continue;const padded='_'+word+'_';for(const n of [3,4])for(let i=0;i+n<=padded.length;i++)features.add('c'+n+':'+padded.slice(i,i+n))}
  const scores=[...m.bias];let matched=0;
  for(const f of features)if(Object.hasOwn(m.weights,f)){matched++;m.weights[f].forEach((x,i)=>scores[i]+=x)}
  if(matched<3)return null;
  const max=Math.max(...scores),exp=scores.map(s=>Math.exp((s-max)/m.scale)),total=exp.reduce((a,b)=>a+b,0);
  const order=scores.map((_,i)=>i).sort((a,b)=>scores[b]-scores[a]);
  const best=exp[order[0]]/total,second=exp[order[1]]/total;
  return best<m.threshold||best-second<m.margin?null:m.labels[order[0]];
 }
 function classify(input){
  const s=String(input||'').toLowerCase().replaceAll('’',"'").trim();
  if(action.test(s)||negated.test(s))return null;
  const words=wordsOf(s),personal=/\b(?:i|im|my|me|myself|feel|feeling)\b/.test(s.replaceAll("'",''));
  const shortDisclosure=words.length<=3&&explicit.test(s);
  if(!personal&&!shortDisclosure)return null;
  if(explicit.test(s)){
   const features=new Set([...words.filter(w=>!stop.has(w)),...words.slice(1).map((w,i)=>words[i]+'_'+w).filter(w=>w.split('_').some(x=>!stop.has(x)))]);
   const scores=model.labels.map(()=>0);let matched=0;
   for(const f of features)if(Object.hasOwn(model.weights,f)){matched++;model.weights[f].forEach((x,i)=>scores[i]+=x)}
   const order=scores.map((_,i)=>i).sort((a,b)=>scores[b]-scores[a]);
   if(matched&&scores[order[0]]-scores[order[1]]>=.45)return model.labels[order[0]];
  }
  if(/\b(?:headache|fever|travel+ing|on the way|stomach ache)\b/.test(s)&&!explicit.test(s))return null;
  const result=humanClassify(s);return result==='neutral'?null:result;
 }
 function topicOf(input){
  const s=String(input||'').toLowerCase();if(action.test(s.trim()))return null;
  const patterns={
   work:/\b(?:work|office|manager|boss|deadline|deadlines|colleague|meeting|workload)\b/,
   study:/\b(?:exam|interview|study|studies|college|assignment|test|placement)\b/,
   coding:/\b(?:code|coding|bug|error|debug|programming|build failed|software|deployment)\b/,
   rest:/\b(?:sleep|slept|rest|exhausted|tired|energy|late night)\b/,
   people:/\b(?:family|friend|friends|relationship|partner|parents|mother|father|argument)\b/,
   money:/\b(?:money|salary|bill|bills|financial|expenses|rent|budget)\b/,
   travel:/\b(?:travel+ing|travel|commute|train|bus|journey)\b/,
   health:/\b(?:headache|sick|ill|health|pain|fever)\b/
  };
  return Object.keys(patterns).find(k=>patterns[k].test(s))||null;
 }
 function observe(text){
  seenInput=true;const state=classify(text),next=topicOf(text);
  if(next){if(next!==topic)askedLast=false;topic=next}
  if(state){feeling=state;remaining=state==='neutral'?0:6;if(state==='neutral'){invited=false;listenOnly=false}}
  else if(remaining>0&&--remaining===0){feeling='neutral';invited=false;listenOnly=false;topic=null}
  return state
 }
 function openConversation(){invited=true;remaining=Math.max(remaining,6)}
 function choose(choices){const fresh=choices.filter(s=>!recent.includes(s)),options=fresh.length?fresh:choices,value=options[(turn++)%options.length];rememberReply(value);return value}
 function rememberReply(value){if(value&&!recent.includes(value))recent.push(value);if(recent.length>8)recent.shift();askedLast=String(value).includes('?')}
 function paceRequest(input){const s=String(input||'').toLowerCase().trim().replace(/[.!?]+$/,'');
  if(/^(?:please\s+)?(?:talk|speak|say it)(?: to me)?\s+(?:more\s+)?(?:slowly|slower)$|^(?:slow down|you.re talking too fast|too fast)$/.test(s)){speed=-.055;return 'Of course. I’ll slow down and leave a little more time between thoughts.'}
  if(/^(?:please\s+)?(?:talk|speak|say it)(?: to me)?\s+(?:more\s+)?(?:quickly|faster)$|^(?:speed up|too slow)$/.test(s)){speed=.05;return 'Sure. I’ll keep it a little quicker and clear.'}
  if(/^(?:normal speed|speak normally|talk normally|reset speech speed)$/.test(s)){speed=0;return 'Back to a natural pace.'}return null
 }
 function style(){const [rate,pitch,pause,listenPause]=({happy:[.53,1.04,150,3],sad:[.46,.98,230,5],stressed:[.47,.99,220,5],frustrated:[.48,.99,200,4],tired:[.46,.98,240,5],unsure:[.48,1,200,4],neutral:[.50,1,160,3]})[feeling];return {rate:Math.min(.59,Math.max(.36,rate+speed))*2,pitch,pause,listenPause}}
 function reasonAck(){return ({sad:'That sounds difficult. Thanks for telling me.',stressed:'That sounds like a lot to juggle. One step at a time.',tired:'That makes sense. Rest matters too.',frustrated:'That sounds frustrating. Let’s be fair to yourself.'})[feeling]||'Thanks for telling me. Let’s take one small step.'}
 function wantsConversation(input){return /^(?:please\s+)?(?:just listen|let me vent|i (?:just )?want to talk|listen to me|let.s (?:just )?talk|can we (?:just )?talk|i don.t want to talk about tasks|no task talk|stop talking about tasks|don.t ask me questions|no more questions)$/i.test(String(input||'').trim().replace(/[.!?]+$/,''))}
 function resumeReview(){listenOnly=false;invited=false;askedLast=false}
 function topicQuestion(){const choices={
  work:['Work sounds like part of what’s on your mind. Is it the workload, the deadline, or something else?','What part of work has been getting to you?','What happened at work today?'],
  study:['Which part of preparing feels hardest?','Is it the preparation or the uncertainty about the result?','What would make the next study session feel manageable?'],
  coding:['What’s the part of the problem you keep getting stuck on?','Was there a particular error that threw you off?','What’s the last thing that worked before it became difficult?'],
  rest:['Did you get a chance to rest properly?','Would a little time away from everything feel helpful?','What would make the rest of today easier on you?'],
  people:['What happened between you and them?','Which part of that conversation has stayed with you?','What would you like them to understand?'],
  money:['What part of the money situation is worrying you most?','Is there a particular expense or decision on your mind?','What would give you a little more breathing room?'],
  travel:['How’s the journey going?','Is the travel making your day more hectic?','Are you heading somewhere or on your way back?'],
  health:['Are you getting a chance to take care of yourself?','What would make you more comfortable right now?','Would you like to talk about how you’re doing?']
 }[topic];return choices?choose(choices):null}
 function reflection(){return choose({
  happy:['I’m glad that went well.','That’s a good moment to enjoy.','Nice. That effort deserves some credit.'],
  sad:['That sounds hard.','You don’t have to rush past that feeling.','I’m sorry it’s been weighing on you.'],
  stressed:['That sounds like a lot to carry.','No need to solve everything all at once.','I can see why that would feel like a lot.'],
  frustrated:['That sounds frustrating.','It’s understandable to need a moment.','It can be draining when things keep going wrong.'],
  tired:['That sounds exhausting.','Rest matters too.','You don’t have to push through everything.'],
  unsure:['You don’t have to have it all figured out.','It’s okay to take your time.','Let’s not rush the decision.'],
  neutral:['I’m listening.','Take your time.','I hear what you’re saying.']
 }[feeling])}
 function situationalReflection(input){
  const s=String(input||'').toLowerCase();
  if(/\b(?:manager|boss)\b/.test(s)&&/\b(?:shouted|yelled|scolded|blamed|insulted)\b/.test(s))return choose(['Being spoken to like that can sting.','A conversation like that can stay with you for a while.']);
  if(/\b(?:too many|piling|more|extra)\b/.test(s)&&/\b(?:tasks|work|assignments|deadlines)\b/.test(s))return choose(['That’s a heavy workload to be handed.','It’s hard to keep up when more work keeps coming in.']);
  if(/\b(?:missed|failed|late)\b/.test(s)&&/\b(?:deadline|exam|test|interview)\b/.test(s))return choose(['A setback like that is hard to take. It doesn’t erase your effort.','One disappointing result doesn’t define all your work.']);
  if(/\b(?:didn.t sleep|no sleep|barely slept|couldn.t sleep)\b/.test(s))return choose(['Running on little sleep makes everything feel harder.','It makes sense to go easier on yourself after a night like that.']);
  if(/\b(?:bug|error|build failed)\b/.test(s)&&/\b(?:stuck|again|keeps|failed|fix)\b/.test(s))return choose(['Getting stuck on the same issue can be draining.','Chasing an error after several tries is frustrating.']);
  return reflection()
 }
 function advice(){return ({
  work:'For now, separate what is urgent from what can wait. Pick one thing you can clarify with your manager or finish in ten minutes.',
  study:'Try one small practice session, then note what confused you. It is easier to build confidence one topic at a time.',
  coding:'Take a short pause, then reproduce the smallest failing case. Fix one error at a time instead of chasing everything.',
  rest:'Give yourself permission to take a proper break. Decide on one realistic thing to do when you feel ready.',
  people:'Give yourself a moment before replying. Write down what actually happened and what you would like to say.',
  money:'Write down the immediate concern and separate what is due soon from what can wait. Avoid rushing into a decision.',
  travel:'Focus on getting there safely. We can plan your next step once you have a quiet moment.',
  health:'Take care of yourself first, and seek appropriate medical help if you need it. Your tasks can wait.'
 })[topic]||'Pick one small thing you can control right now. You don’t have to solve the entire situation today.'}
 function reply(input,stated){
  const s=String(input||'').toLowerCase().trim().replace(/[.!?]+$/,'');
  if(wantsConversation(input)){listenOnly=true;openConversation();askedLast=false;return choose(['Of course. I’m listening. No task talk unless you ask for it.','Sure. Take your time; you don’t need to explain everything at once.','Go ahead. I can just listen for a bit.'])}
  if(/^(?:thanks|thank you|thank you so much)$/.test(s))return choose(['Anytime.','You’re welcome.','Glad I could help.']);
  if(/^(?:hi|hello|hey)(?:[ ,]+(?:spidey|buddy|friend))?$|^(?:how are you|whats up|what.s up|hey buddy|hey friend)$/.test(s)){openConversation();return choose(['Hey! How has your day been so far?','Hey, good to hear from you. What’s on your mind?','Hi! How are things going today?'])}
  if(/^(?:give me (?:some )?advice|give me (?:a )?suggestion|help me with (?:this|that|it)|what should i do about (?:this|that|it)|what do you suggest|help me figure it out)$/.test(s)){listenOnly=false;openConversation();return advice()}
  if(invited&&s==='no'){listenOnly=true;return 'No problem. We can leave it there for now.'}
  if(invited&&/^(?:yes|yeah|sure|okay)$/.test(s))return choose(['Go ahead, I’m listening.','Take your time.','Tell me a little more when you’re ready.']);
  if(action.test(s)||/^(?:what (?:should i do|is next)|plan my day|status|how am i doing|show my progress|motivate me|encourage me|cancel|stop|confirm)\b/.test(s))return null;
  if(stated==='neutral'){invited=false;listenOnly=false;return choose(['Glad you’re doing okay.','Good to hear. What’s on your mind today?','Nice. Is there anything you’d like to talk about?'])}
  if(stated){
   const shouldAsk=!listenOnly&&!askedLast;openConversation();
   if(shouldAsk&&topic){const reflect=situationalReflection(input),question=topicQuestion();if(question)return reflect+' '+question}
   if(!shouldAsk)return situationalReflection(input);
   return choose({
    happy:['That’s worth celebrating! What went well today?','I’m glad to hear that. What made today a good day?'],
    sad:['That sounds hard. Want to tell me what happened?','I’m sorry it’s been rough. What’s been on your mind?'],
    stressed:['Sounds like you have a lot on your mind. What’s weighing on you most?','Let’s slow down. What is making today difficult?'],
    frustrated:['That sounds frustrating. What part has been the hardest?','I hear you. What happened?'],
    tired:['Sounds like you’ve had a long day. What would help you recharge?','You don’t have to push through everything. Did you get a break?'],
    unsure:['It’s okay not to have it figured out yet. Which part feels unclear?','What are you choosing between?']
   }[stated]);
  }
  const personal=/\b(?:i|im|my|me|myself|feel|feeling)\b/.test(s.replaceAll("'",''));
  if((invited||topic&&personal)&&s.length<=400&&!/^(?:what|how|why|when|who|which|please|create|add|new|schedule|reschedule|delete|remove|restore|complete|finish|start|rename|list|show|search|research|look up|explain|remember|set|update|mark|read|move|call|remind)\b/.test(s)){
   const shouldAsk=!listenOnly&&!askedLast;openConversation();if(shouldAsk)return topicQuestion()||choose(['What part of that has stayed on your mind?','What happened next?','Would you rather talk it through or hear a suggestion?']);return situationalReflection(input)
  }
  return null
 }
 return {classify,humanClassify,observe,paceRequest,style,reply,reasonAck,seedMood,safetyConcern,safetyReply,rememberReply,wantsConversation,resumeReview,feeling:()=>feeling,topic:()=>topic,listeningOnly:()=>listenOnly}
}
