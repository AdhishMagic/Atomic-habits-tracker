// Local CLINC150-derived classifier, serialized with aggregate weights.
export function clincIntentModel(model){
 function human(input){
  const words=String(input||'').toLowerCase().replaceAll('’',"'").replaceAll("'",'').match(/[a-z]+/g)||[];
  const features=new Set([...words,...words.slice(1).map((w,i)=>words[i]+'_'+w)]);
  for(const w of words){if(w.length<4)continue;const p='_'+w+'_';for(const n of [3,4])for(let i=0;i+n<=p.length;i++)features.add('c'+n+':'+p.slice(i,i+n))}
  const scores=[...model.bias];let matched=0;
  for(const f of features)if(Object.hasOwn(model.weights,f)){matched++;model.weights[f].forEach((v,i)=>scores[i]+=v)}
  if(!matched)return null;
  const max=Math.max(...scores),exps=scores.map(s=>Math.exp((s-max)/model.scale)),total=exps.reduce((a,b)=>a+b,0),order=scores.map((_,i)=>i).sort((a,b)=>scores[b]-scores[a]);
  const first=exps[order[0]]/total,second=exps[order[1]]/total;
  if(first<model.threshold||first-second<model.margin)return null;
  const label=model.labels[order[0]];return label==='other'?null:label;
 }
 function classify(value){
  const s=String(value||'').toLowerCase().trim().replaceAll('’',"'").replace(/[.!?]+$/,'');
  if(!s)return null;
  if(/^(?:yes|yeah|yep|sure|yes please|alright|sounds good|okay sure|go ahead)$/.test(s))return 'ack';
  if(/^(?:no|nope|no thanks|not now|not right now|maybe later)$/.test(s))return 'decline';
  if(/^(?:fine|good|all good|not bad|okay|alright|i(?:'m| am) (?:fine|good|okay|alright)|i(?:'m| am) doing (?:fine|well|good)|doing well)(?: thanks)?$/.test(s))return 'fine';
  if(/^(?:please\s+)?(?:plan (?:my |the |for the |for my )?day|plan (?:for )?today|make (?:a |my )?(?:daily |day )?plan(?: for today)?|what(?:'s| is) (?:my |the )?plan (?:for today|for the day)|what should i (?:do|focus on)(?: today| now)?|what(?:'s| is) next|today.s plan|daily plan|help me plan (?:my day|today))$/.test(s))return 'plan_day';
  if(/^(?:list|show|read|review) (?:my |all |the )?(?:open |pending |unfinished )?tasks$|^(?:what tasks are left|what tasks do i have|what is on my task list|what do i have to do today)$/.test(s))return 'list_tasks';
  if(/^(?:repeat|repeat that|say that again|what did you say|could you repeat that)$/.test(s))return 'repeat';
  if(/^(?:(?:please|can you|could you|would you)\s+)?(?:create|add|complete|finish|delete|remove|rename|update|move|schedule|reschedule|start|restore|mark|set|search|research|look up|call me|remind me)\b/.test(s))return null;
  const label=human(s);
  if(['fine','ack','decline'].includes(label))return null;
  if(label==='identity'&&!/\b(?:you|your|bot|assistant|edith|spidey)\b/.test(s))return null;
  if(label==='task_help'&&!/\b(?:task|tasks|calendar|schedule|project|remind|reminder|timer|alarm)\b/.test(s))return null;
  if(label==='plan_day'&&!/\b(?:plan|calendar|schedule|agenda|today|day|busy|priority|priorities|work|meeting)\b/.test(s))return null;
  if(label==='list_tasks'&&!/\b(?:task|tasks|list|todo|to do|pending|unfinished|checklist)\b/.test(s))return null;
  if(label==='time'&&!/\b(?:time|clock|hour)\b/.test(s))return null;
  if(label==='date'&&!/\b(?:date|day|today|weekday)\b/.test(s))return null;
  return label
 }
 return {classify,human}
}
