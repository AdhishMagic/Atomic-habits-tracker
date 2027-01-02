export function chatIntentModel(model){
 const action=/^(?:(?:please|can you|could you)\s+)?(?:create|add|complete|finish|delete|remove|rename|update|list|show|search|research|look up|schedule|reschedule|start|restore|mark|set|move|remind me|call me)\b/;
 function classify(value){
  const s=String(value||'').toLowerCase().trim().replaceAll('’',"'").replace(/[.!?]+$/,'');
  if(!s||action.test(s))return null;
  if(/\b(?:hear|hearing|heard|listen|listening|audio|microphone|voice)\b/.test(s)&&/\b(?:you|mic|microphone)\b/.test(s)&&(/^(?:are|can|could|do|did|is|why|hello|hey)\b/.test(s)||/\b(?:not|cant|can.t)\b/.test(s)))return 'hearing';
  if(/^(?:who (?:are you|is speaking to me|am i talking to)|what(?:'s| is) your name(?: again)?|what should i call you|tell me your name|introduce yourself)$/.test(s))return 'identity';
  if(/^(?:are you (?:still )?(?:there|here|online|available|awake|with me)|(?:hello|hey) are you there|you there(?: buddy)?|did you get my message)$/.test(s))return 'presence';
  if(/^how(?:'s| is| are) (?:things|everything)(?: with you| going)?$/.test(s))return 'wellbeing';
  if(/^what can i do with you$/.test(s))return 'capabilities';
  const words=s.replace(/'/g,'').match(/[a-z]+/g)||[];
  const f=new Set([...words,...words.slice(1).map((w,i)=>words[i]+'_'+w)]);
  for(const w of words)if(w.length>=5)for(let i=0;i+4<=w.length;i++)f.add('c:'+w.slice(i,i+4));
  const scores=model.labels.map(()=>0);let matched=0;
  for(const x of f)if(Object.hasOwn(model.weights,x)){matched++;model.weights[x].forEach((v,i)=>scores[i]+=v)}
  const order=scores.map((_,i)=>i).sort((a,b)=>scores[b]-scores[a]);
  if(!matched||scores[order[0]]-scores[order[1]]<400)return null;
  const label=model.labels[order[0]],g={
   greeting:/^(?:hi|hello|hey|howdy|greetings|good morning|good afternoon|good evening|morning)\b/,
   wellbeing:/^(?:how (?:are|have|is|s)|what(?:.s| is| are) (?:up|you doing)|are you okay)\b/,
   thanks:/\b(?:thank|thanks|appreciate|cheers)\b/,
   goodbye:/\b(?:bye|goodbye|good night|see you|catch you|talk to you later|take care)\b/,
   capabilities:/\b(?:what can you|what can i ask|how can you|capabilities|abilities|features|purpose|how do i use|what help)\b/,
   bored:/\b(?:bored|nothing (?:interesting|to do)|free time|killing time|idle)\b/,
   joke:/\b(?:joke|funny|laugh|humor)\b/,
   chat:/\b(?:chat|conversation|talk|company)\b/,
   time:/\b(?:time|clock)\b/,
   date:/\b(?:date|day of the week|what day|which day|today.s day)\b/,
   identity:/\b(?:your name|who are you|call you|introduce yourself|speaking to me)\b/,
   presence:/\b(?:there|here|online|available|awake|with me|get my message)\b/
  };
  return g[label]?.test(s)?label:null;
 }
 function reply(intent,{name='Spidey',fromVoice=false,micEnabled=false,micListening=false,now=new Date()}={}){
  if(intent==='hearing'){
   if(fromVoice)return 'Yes, I received your voice message. I’ll listen again after my reply.';
   if(!micEnabled)return 'I got your text. The microphone is muted or unavailable. Tap the microphone to speak, and I’ll show you when it’s listening.';
   return micListening?'I received your text. The microphone was active, and I’ll listen again after this reply.':'I received your text. I’ll try listening again after this reply; watch for the Listening status.';
  }
  if(intent==='time')return 'It’s '+new Intl.DateTimeFormat('en-IN',{timeZone:'Asia/Kolkata',hour:'numeric',minute:'2-digit',hour12:true}).format(now)+' IST.';
  if(intent==='date')return 'Today is '+new Intl.DateTimeFormat('en-IN',{timeZone:'Asia/Kolkata',weekday:'long',day:'numeric',month:'long',year:'numeric'}).format(now)+'.';
  return ({
   identity:'You call me '+name+', your personal Spidey Tracker coach. You can change my name whenever you like.',
   presence:'I’m here! I received your message. What’s on your mind?',
   greeting:'Hey! Good to hear from you. How’s your day going?',
   wellbeing:'I’m here and ready to chat. How are things with you today?',
   thanks:'Anytime. Glad I could help.',
   goodbye:'Take care. We can catch up whenever you’re ready.',
   capabilities:'We can talk, review your day, plan or update tasks and projects, and look up public topics. I’ll ask before changing your tracker.',
   bored:'A quiet moment, huh? Want to chat about something fun, or find one small thing to enjoy?',
   joke:'Why did the programmer go broke? Because they used up all their cache.',
   chat:'Of course. We don’t have to talk about tasks. What’s on your mind?'
  })[intent]||null;
 }
 return {classify,reply}
}
