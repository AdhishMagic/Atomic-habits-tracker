"""Train a local text-intent model using CLINC150 official partitions.
Raw public utterances are kept outside the repo; only aggregate coefficients
and evaluation statistics ship. No user chats or remote inference.
"""
import argparse, hashlib, json, re
from pathlib import Path
import numpy as np
from sklearn.feature_extraction.text import CountVectorizer
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import accuracy_score, f1_score

ROOT=Path(__file__).resolve().parents[1]
GROUPS={
 'greeting':'greeting','goodbye':'goodbye','thanks':'thank_you',
 'identity':'what_is_your_name who_made_you are_you_a_bot who_do_you_work_for how_old_are_you where_are_you_from what_are_your_hobbies',
 'capabilities':'what_can_i_ask_you','joke':'tell_joke','time':'time','date':'date',
 'plan_day':'calendar how_busy meeting_schedule','list_tasks':'todo_list',
 'ack':'yes','decline':'no','unsure':'maybe','repeat':'repeat',
 'task_help':'todo_list_update calendar_update reminder reminder_update schedule_meeting alarm timer',
 'public_topic':'fun_fact definition meaning_of_life',
}
MAPPING={v:k for k,vs in GROUPS.items() for v in vs.split()}
SCALE=100
def features(text):
 w=re.findall('[a-z]+',text.lower().replace("'",'').replace('’',''))
 out=set(w+[a+'_'+b for a,b in zip(w,w[1:])])
 for word in w:
  if len(word)<4: continue
  p='_'+word+'_'
  for n in (3,4):
   out.update(f'c{n}:'+p[i:i+n] for i in range(len(p)-n+1))
 return out

def main():
 p=argparse.ArgumentParser();p.add_argument('--data',type=Path,required=True);a=p.parse_args()
 d=json.loads(a.data.read_text())
 def split(which):
  examples=d[which]+d.get('oos_'+which,[])
  return [x[0] for x in examples],[MAPPING.get(x[1],'other') for x in examples]
 tr,ty=split('train');va,vy=split('val');te,ey=split('test')
 # Add training-only personal-planner paraphrases, not the screenshot/test
 # utterances, plus existing V3 synthetic small-talk examples.
 local={
  'plan_day':['organize my day today','make a sensible plan for today','help me prioritize my day','let us organize todays work','make a daily schedule for me','what should i tackle today','help me decide todays priorities','how should i spend my day','can we plan my day','make a work plan for today','tell me my priorities for today','what should i focus on this morning','need a plan for today','help me plan the rest of today','plan todays work and tasks','suggest a daily routine'],
  'list_tasks':['show my tasks','what tasks are left','which tasks have i got left','list all unfinished things','what is still pending','tell me my open tasks','read my checklist','show the work i have to finish','give me my task list','review the list of things i need to do','what tasks do i need to complete'],
  'ack':['yep','sure thing','alright then','yes please','sounds good','okay lets do it','yeah go ahead','absolutely','okay sure','that sounds fine'],
  'decline':['no thanks','not right now','not now please','leave it','maybe later','not today','nope'],
  'repeat':['say that again','could you repeat yourself','repeat what you said','i missed that last part','please say it once more'],
  'fine':['im doing fine','things are okay today','feeling alright','i am good thanks','doing well today','not bad','i am feeling okay','everything is fine','i feel good right now','i am doing pretty well','all good with me','im okay now'],
  'task_help':['i need to add something to my list','help me make a new task','i want to schedule some work','help me organize a project','can you remind me about a task','i want to update a task'],
 }
 original=json.loads((ROOT/'coach-training/chat_intents.json').read_text())['training']
 for label,rows in original.items():
  if label in set(GROUPS)|{'hearing','presence','wellbeing','bored','chat'}:
   local.setdefault(label,[]).extend(rows)
  else:local.setdefault('other',[]).extend(rows)
 for label,items in local.items():
  tr.extend(items);ty.extend([label]*len(items))
 vectorizer=CountVectorizer(analyzer=features,binary=True,min_df=3,max_features=6500)
 X=vectorizer.fit_transform(tr)
 clf=LogisticRegression(C=.65,class_weight='balanced',max_iter=220,random_state=41)
 clf.fit(X,ty)
 labels=list(clf.classes_);weights=np.rint(clf.coef_*SCALE).astype(int);bias=np.rint(clf.intercept_*SCALE).astype(int)
 def predict(xs):
  s=(vectorizer.transform(xs)@weights.T+bias)/SCALE;e=np.exp(s-s.max(axis=1,keepdims=True));return e/e.sum(axis=1,keepdims=True)
 def metrics(probs,ys,t,gap=.12):
  top=probs.argmax(axis=1);pred=np.array(labels)[top];ps=np.sort(probs,axis=1);truth=np.array(ys)
  accepted=(ps[:,-1]>=t)&(ps[:,-1]-ps[:,-2]>=gap)&(pred!='other')
  supported=truth!='other'
  return {'rows':len(ys),'accuracy':round(float(accuracy_score(ys,pred)),4),'macro_f1':round(float(f1_score(ys,pred,average='macro',zero_division=0)),4),
    'supported_rows':int(supported.sum()),'supported_accuracy':round(float(accuracy_score(truth[supported],pred[supported])),4),
    'accepted':int(accepted.sum()),'accepted_accuracy':round(float(accuracy_score(truth[accepted],pred[accepted])),4) if accepted.any() else None,
    'supported_coverage':round(float((accepted&supported).sum()/supported.sum()),4),
    'out_of_scope_false_accept_rate':round(float((accepted&~supported).sum()/(~supported).sum()),4)}
 vp=predict(va);candidates=[(t,metrics(vp,vy,t)) for t in [.45,.55,.65,.70,.75,.80,.85,.90]]
 ok=[(t,m) for t,m in candidates if (m['accepted_accuracy'] or 0)>=.90 and m['out_of_scope_false_accept_rate']<=.03]
 threshold=max(ok,key=lambda z:z[1]['supported_coverage'])[0] if ok else .90
 model={'labels':labels,'scale':SCALE,'threshold':threshold,'margin':.12,'bias':bias.tolist(),'weights':{k:weights[:,i].tolist() for k,i in sorted(vectorizer.vocabulary_.items())}}
 report={'source':'https://github.com/clinc/oos-eval','paper':'https://aclanthology.org/D19-1131/','license':'CC BY 3.0 Unported','sha256':hashlib.sha256(a.data.read_bytes()).hexdigest(),
 'public_training_rows':len(d['train'])+len(d['oos_train']),'public_supported_training_rows':sum(x!='other' for x in split('train')[1]),'local_training_rows':sum(map(len,local.values())),'features':len(vectorizer.vocabulary_),'labels':labels,'mapping':GROUPS,'threshold':threshold,'margin':.12,'validation':metrics(vp,vy,threshold),'test':metrics(predict(te),ey,threshold),'sklearn_version':__import__('sklearn').__version__}
 (ROOT/'coach-training/clinc_intent_metrics.json').write_text(json.dumps(report,indent=2)+'\n')
 (ROOT/'atomic-habit/worker/clinc_intent_weights.js').write_text('// Derived from CLINC150, CC BY 3.0. See coach-training/CLINC_MODEL.md.\nexport const clincIntentWeights='+json.dumps(model,separators=(',',':'))+';\n')
 packed=json.dumps(model,separators=(',',':'))
 (ROOT/'flutter_app/lib/clinc_intent_weights.dart').write_text("// Derived from CLINC150, CC BY 3.0. See coach-training/CLINC_MODEL.md.\nconst clincModelJson = r"+chr(39)*3+packed+chr(39)*3+";\n")
 print(json.dumps(report,indent=2))
if __name__=='__main__':main()
