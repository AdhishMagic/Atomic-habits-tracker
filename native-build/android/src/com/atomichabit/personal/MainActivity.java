package com.atomichabit.personal;

import android.Manifest;
import android.app.*;
import android.content.*;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.net.Uri;
import android.os.*;
import android.speech.*;
import android.speech.tts.*;
import java.util.Locale;
import org.json.JSONArray;
import android.util.Base64;
import android.view.*;
import android.webkit.*;
import android.widget.*;
import java.io.OutputStream;
import java.io.ByteArrayOutputStream;
import java.util.ArrayList;
import java.util.UUID;
import org.json.JSONObject;

public class MainActivity extends Activity {
 private static final String SITE="https://atomic-habit-personal-tracker.humblecrown128.chatgpt.site";
 private static final String HOST="atomic-habit-personal-tracker.humblecrown128.chatgpt.site";
 private static final int FILE=101,SPEECH=102,SAVE=103,MIC=104,NOTIFY=105;
 private WebView web;private LinearLayout fallbackBar;private ProgressBar progress;private ValueCallback<Uri[]> fileChoice;private PermissionRequest pendingMic;
 private WebMessagePort callPort;private TextToSpeech tts;private boolean ttsReady=false;private SpeechRecognizer callRecognizer;private int callListenId=-1;private static final int CALL_NOTIFY=106,CALL_MIC=107;private String pendingSpeech;private byte[] pendingDownload;private int pendingTimerMinutes=0;private TextView title;
 private boolean trackerUrl(String url){try{Uri u=Uri.parse(url);return "https".equalsIgnoreCase(u.getScheme())&&HOST.equalsIgnoreCase(u.getHost())&&(u.getPort()==-1||u.getPort()==443);}catch(Exception e){return false;}}
 private boolean allowed(String raw){try{Uri u=Uri.parse(raw);String h=u.getHost();return "https".equalsIgnoreCase(u.getScheme())&&h!=null&&(u.getPort()==-1||u.getPort()==443)&&(h.equalsIgnoreCase(HOST)||h.equals("chatgpt.com")||h.endsWith(".chatgpt.com")||h.equals("openai.com")||h.endsWith(".openai.com"));}catch(Exception e){return false;}}
 private void say(String text){Toast.makeText(this,text,Toast.LENGTH_LONG).show();}
 private void external(String url){try{Uri u=Uri.parse(url);if(!"https".equalsIgnoreCase(u.getScheme())){say("Only secure HTTPS links are allowed.");return;}startActivity(new Intent(Intent.ACTION_VIEW,u));}catch(Exception e){say("No browser is available.");}}
 private Button button(String label,Runnable action){Button b=new Button(this);b.setText(label);b.setTextSize(12);b.setAllCaps(false);b.setMinHeight(44);b.setOnClickListener(v->action.run());return b;}
 @Override public void onCreate(Bundle state){super.onCreate(state);getWindow().setStatusBarColor(Color.rgb(16,25,45));getWindow().setNavigationBarColor(Color.rgb(16,25,45));
  LinearLayout root=new LinearLayout(this);root.setOrientation(LinearLayout.VERTICAL);root.setBackgroundColor(Color.rgb(8,15,30));
  root.setOnApplyWindowInsetsListener((v,insets)->{if(Build.VERSION.SDK_INT>=30){android.graphics.Insets p=insets.getInsets(WindowInsets.Type.systemBars());v.setPadding(p.left,p.top,p.right,p.bottom);}else v.setPadding(insets.getSystemWindowInsetLeft(),insets.getSystemWindowInsetTop(),insets.getSystemWindowInsetRight(),insets.getSystemWindowInsetBottom());return insets;});
  fallbackBar=new LinearLayout(this);fallbackBar.setOrientation(LinearLayout.HORIZONTAL);fallbackBar.setGravity(Gravity.CENTER_VERTICAL);fallbackBar.setBackgroundColor(Color.rgb(16,25,45));title=new TextView(this);title.setText("Atomic Habit");title.setTextColor(Color.WHITE);title.setTextSize(16);title.setPadding(14,8,12,8);fallbackBar.addView(title,new LinearLayout.LayoutParams(0,-2,1));Button more=button("⋯",()->{});more.setContentDescription("App options");more.setOnClickListener(v->{PopupMenu menu=new PopupMenu(this,more);menu.getMenu().add("Reload");menu.getMenu().add("Open in browser");menu.getMenu().add("Lock-screen timer");menu.getMenu().add("Detox");menu.setOnMenuItemClickListener(item->{String name=item.getTitle().toString();if(name.equals("Reload"))web.reload();else if(name.equals("Open in browser"))external(SITE);else if(name.equals("Lock-screen timer"))timer();else startActivity(new Intent(this,DetoxActivity.class));return true;});menu.show();});fallbackBar.addView(more);root.addView(fallbackBar);
  progress=new ProgressBar(this,null,android.R.attr.progressBarStyleHorizontal);root.addView(progress,new LinearLayout.LayoutParams(-1,4));
  web=new WebView(this);web.setBackgroundColor(Color.rgb(8,15,30));root.addView(web,new LinearLayout.LayoutParams(-1,0,1));setContentView(root);configure();if(getIntent().getBooleanExtra("incoming_call",false)){CallReceiver.cancelNotification(this);web.loadUrl(SITE+"/?native=android&view=coach&incoming=1");}else if(state==null)web.loadUrl(SITE+"/?native=android");else if(web.restoreState(state)==null)web.loadUrl(SITE+"/?native=android");
  TimerReceiver.channels(this);CallReceiver.channel(this);tts=new TextToSpeech(this,status->{if(status==TextToSpeech.SUCCESS){ttsReady=true;tts.setLanguage(new Locale("en","IN"));tts.setSpeechRate(.96f);}});
 }
 private void configure(){WebView.setWebContentsDebuggingEnabled(false);WebSettings s=web.getSettings();s.setJavaScriptEnabled(true);s.setDomStorageEnabled(true);s.setAllowFileAccess(false);s.setAllowContentAccess(false);s.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);s.setJavaScriptCanOpenWindowsAutomatically(false);s.setSupportMultipleWindows(false);s.setMediaPlaybackRequiresUserGesture(true);CookieManager.getInstance().setAcceptCookie(true);CookieManager.getInstance().setAcceptThirdPartyCookies(web,false);
  web.setWebViewClient(new WebViewClient(){
   @Override public boolean shouldOverrideUrlLoading(WebView v,WebResourceRequest r){if(!r.isForMainFrame())return false;String u=r.getUrl().toString();if(allowed(u))return false;external(u);return true;}
   @Override public void onPageFinished(WebView v,String url){progress.setVisibility(View.GONE);if(trackerUrl(url))connectCall();else{fallbackBar.setVisibility(View.VISIBLE);closeCallPort();}if(pendingSpeech!=null&&trackerUrl(url)){String text=pendingSpeech;pendingSpeech=null;web.evaluateJavascript("(function(){var e=document.getElementById('coachInput');if(e){e.value="+JSONObject.quote(text)+";e.focus();}})();",null);}}
  });
  web.setWebChromeClient(new WebChromeClient(){
   @Override public void onProgressChanged(WebView v,int p){progress.setVisibility(p==100?View.GONE:View.VISIBLE);progress.setProgress(p);}
   @Override public boolean onShowFileChooser(WebView view,ValueCallback<Uri[]> cb,FileChooserParams p){if(!trackerUrl(web.getUrl())){cb.onReceiveValue(null);return true;}if(fileChoice!=null)fileChoice.onReceiveValue(null);fileChoice=cb;try{Intent i=new Intent(Intent.ACTION_OPEN_DOCUMENT);i.addCategory(Intent.CATEGORY_OPENABLE);i.setType("*/*");i.putExtra(Intent.EXTRA_MIME_TYPES,new String[]{"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet","text/csv","text/plain"});startActivityForResult(i,FILE);}catch(Exception ex){fileChoice.onReceiveValue(null);fileChoice=null;say("File picker unavailable.");}return true;}
   @Override public void onPermissionRequest(PermissionRequest req){runOnUiThread(()->{
    if(!trackerUrl(req.getOrigin().toString())||!trackerUrl(web.getUrl())){req.deny();return;}
    boolean audio=false;for(String r:req.getResources())if(PermissionRequest.RESOURCE_AUDIO_CAPTURE.equals(r))audio=true;if(!audio){req.deny();return;}
    new AlertDialog.Builder(MainActivity.this).setTitle("Allow microphone?").setMessage("Allow Atomic Habit to use your microphone for this voice command?").setNegativeButton("No",(d,w)->req.deny()).setPositiveButton("Allow",(d,w)->{if(checkSelfPermission(Manifest.permission.RECORD_AUDIO)==PackageManager.PERMISSION_GRANTED)req.grant(new String[]{PermissionRequest.RESOURCE_AUDIO_CAPTURE});else{pendingMic=req;requestPermissions(new String[]{Manifest.permission.RECORD_AUDIO},MIC);}}).setOnCancelListener(d->req.deny()).show();
   });}
   @Override public void onPermissionRequestCanceled(PermissionRequest req){if(pendingMic==req)pendingMic=null;}
  });
  web.setDownloadListener((url,userAgent,disposition,mime,length)->{if(trackerUrl(web.getUrl())&&url.startsWith("blob:"+SITE+"/"))saveBlob(url,mime);else if(trackerUrl(url))external(url);else say("Download is available from the tracker in your browser.");});
 }
 private void saveBlob(String url,String mime){
  final boolean csv=mime!=null&&mime.toLowerCase().contains("csv");final String type=csv?"text/csv":"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet";
  if(pendingDownload!=null){say("Finish saving the current download first.");return;}
  try{String nonce=UUID.randomUUID().toString();WebMessagePort[] ports=web.createWebMessageChannel();
   ports[0].setWebMessageCallback(new WebMessagePort.WebMessageCallback(){
    ByteArrayOutputStream buffer;int expected=0,part=0;String filename=csv?"Atomic-Habit.csv":"Atomic-Habit.xlsx";
    @Override public void onMessage(WebMessagePort port,WebMessage message){try{
     if(!trackerUrl(web.getUrl()))throw new Exception("Untrusted page");String raw=message.getData();if(raw==null||raw.length()>100000)throw new Exception("Invalid chunk");JSONObject j=new JSONObject(raw);String kind=j.optString("type");
     if("begin".equals(kind)){if(buffer!=null||pendingDownload!=null)throw new Exception("Busy");expected=j.optInt("size",0);if(expected<=0||expected>12*1024*1024)throw new Exception("File too large");String name=j.optString("name","");if(name.matches("[A-Za-z0-9._-]{1,120}")&&(csv?name.endsWith(".csv"):name.endsWith(".xlsx")))filename=name;buffer=new ByteArrayOutputStream(Math.min(expected,65536));}
     else if("part".equals(kind)){if(buffer==null||j.optInt("idx",-1)!=part++)throw new Exception("Unexpected chunk");byte[] bytes=Base64.decode(j.getString("data"),Base64.DEFAULT);if(bytes.length>49152||buffer.size()+bytes.length>expected)throw new Exception("File too large");buffer.write(bytes);}
     else if("finish".equals(kind)){if(buffer==null||buffer.size()!=expected)throw new Exception("Incomplete file");pendingDownload=buffer.toByteArray();buffer=null;Intent i=new Intent(Intent.ACTION_CREATE_DOCUMENT);i.addCategory(Intent.CATEGORY_OPENABLE);i.setType(type);i.putExtra(Intent.EXTRA_TITLE,filename);startActivityForResult(i,SAVE);port.close();}
     else throw new Exception("Invalid export");
    }catch(Exception ex){buffer=null;pendingDownload=null;port.close();say("Export could not be saved here. Use the browser to export.");}}
   });
   String script="(function(){const url="+JSONObject.quote(url)+";const fn=async function(e){if(e.data!=="+JSONObject.quote(nonce)+"||!e.ports.length)return;window.removeEventListener('message',fn);const p=e.ports[0];try{const b=await fetch(url).then(r=>r.blob());if(b.size>12582912)throw Error('large');const name=window.atomicDownloadNames?.get(url)||'';p.postMessage(JSON.stringify({type:'begin',size:b.size,name}));let idx=0;for(let offset=0;offset<b.size;offset+=32768){const slice=new Uint8Array(await b.slice(offset,offset+32768).arrayBuffer());let raw='';for(const v of slice)raw+=String.fromCharCode(v);p.postMessage(JSON.stringify({type:'part',idx:idx++,data:btoa(raw)}));}p.postMessage(JSON.stringify({type:'finish'}));}catch(err){p.postMessage(JSON.stringify({type:'error'}));}};window.addEventListener('message',fn);})();";
   web.evaluateJavascript(script,result->{if(trackerUrl(web.getUrl()))web.postWebMessage(new WebMessage(nonce,new WebMessagePort[]{ports[1]}),Uri.parse(SITE));else ports[0].close();});
  }catch(Exception e){say("Export is available from the tracker in Chrome.");}
 }
 private void voice(){new AlertDialog.Builder(this).setTitle("Voice command").setMessage("Your Android speech recognition provider may process audio. No AI API key is used. Review the transcript in the tracker before confirming any action.").setNegativeButton("Cancel",null).setPositiveButton("Speak",(d,w)->{try{Intent i=new Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH);i.putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL,RecognizerIntent.LANGUAGE_MODEL_FREE_FORM);i.putExtra(RecognizerIntent.EXTRA_LANGUAGE,"en-IN");i.putExtra(RecognizerIntent.EXTRA_PROMPT,"Speak a task command");startActivityForResult(i,SPEECH);}catch(Exception e){say("No device speech recognition provider. Type in the assistant.");}}).show();}
 private void timer(){long end=TimerReceiver.end(this);String current=end>System.currentTimeMillis()?"Current session: "+((end-System.currentTimeMillis()+59999)/60000)+" min remaining. ":"";new AlertDialog.Builder(this).setTitle("Native focus timer").setMessage(current+"The countdown can appear in Android notifications, including the lock screen if your settings allow. Battery optimization can delay the completion alert.").setPositiveButton("25 minutes",(d,w)->beginTimer(25)).setNeutralButton("15 minutes",(d,w)->beginTimer(15)).setNegativeButton("Stop timer",(d,w)->{TimerReceiver.cancel(this);say("Focus timer stopped.");}).show();}
 private void beginTimer(int minutes){if(Build.VERSION.SDK_INT>=33&&checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED){pendingTimerMinutes=minutes;requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS},NOTIFY);}else{TimerReceiver.start(this,minutes);say("Focus countdown started.");}}
 @Override public void onRequestPermissionsResult(int c,String[] p,int[] g){super.onRequestPermissionsResult(c,p,g);if(c==CALL_NOTIFY){postNotificationStatus();CallReceiver.schedule(this);}else if(c==CALL_MIC){int id=callListenId;if(id>=0){if(g.length>0&&g[0]==PackageManager.PERMISSION_GRANTED)listenCall(id);else postCall("speech",id,"");}}else if(c==MIC&&pendingMic!=null){PermissionRequest r=pendingMic;pendingMic=null;if(g.length>0&&g[0]==PackageManager.PERMISSION_GRANTED&&trackerUrl(web.getUrl()))r.grant(new String[]{PermissionRequest.RESOURCE_AUDIO_CAPTURE});else r.deny();}else if(c==NOTIFY&&pendingTimerMinutes>0){TimerReceiver.start(this,pendingTimerMinutes);pendingTimerMinutes=0;say(g.length>0&&g[0]==PackageManager.PERMISSION_GRANTED?"Lock-screen countdown started.":"Timer started; notifications are disabled.");}}
 @Override protected void onActivityResult(int c,int r,Intent data){super.onActivityResult(c,r,data);if(c==FILE&&fileChoice!=null){fileChoice.onReceiveValue(WebChromeClient.FileChooserParams.parseResult(r,data));fileChoice=null;}
  else if(c==SPEECH&&r==RESULT_OK&&data!=null){ArrayList<String> list=data.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS);if(list!=null&&!list.isEmpty()){pendingSpeech=list.get(0);web.loadUrl(SITE+"/?view=coach");}}
  else if(c==SAVE){try{if(r==RESULT_OK&&data!=null&&data.getData()!=null&&pendingDownload!=null){try(OutputStream out=getContentResolver().openOutputStream(data.getData())){if(out==null)throw new Exception();out.write(pendingDownload);}say("File saved.");}}catch(Exception e){say("File could not be saved.");}finally{pendingDownload=null;}}
 }

 private void closeCallPort(){if(callPort!=null){try{callPort.close();}catch(Exception ignored){}callPort=null;}stopCallVoice();}
 private void postCall(String type,int id,String text){if(callPort==null||!trackerUrl(web.getUrl()))return;try{JSONObject j=new JSONObject();j.put("type",type);j.put("id",id);if(text!=null)j.put("text",text);callPort.postMessage(new WebMessage(j.toString()));}catch(Exception ignored){}}
 private void postNotificationStatus(){if(callPort==null)return;try{JSONObject j=new JSONObject();j.put("type","notification");j.put("allowed",TimerReceiver.canNotify(this)&&getSystemService(NotificationManager.class).areNotificationsEnabled());callPort.postMessage(new WebMessage(j.toString()));}catch(Exception ignored){}}
 private void stopCallVoice(){callListenId=-1;if(tts!=null)tts.stop();if(callRecognizer!=null){callRecognizer.cancel();callRecognizer.destroy();callRecognizer=null;}}
 private void listenCall(int id){
  if(!trackerUrl(web.getUrl())||!hasWindowFocus()){postCall("speech",id,"");return;}stopCallVoice();callListenId=id;
  if(checkSelfPermission(Manifest.permission.RECORD_AUDIO)!=PackageManager.PERMISSION_GRANTED){requestPermissions(new String[]{Manifest.permission.RECORD_AUDIO},CALL_MIC);return;}
  try{if(!SpeechRecognizer.isRecognitionAvailable(this)){postCall("speech",id,"");return;}
   callRecognizer=SpeechRecognizer.createSpeechRecognizer(this);
   callRecognizer.setRecognitionListener(new RecognitionListener(){
    public void onReadyForSpeech(Bundle b){} public void onBeginningOfSpeech(){} public void onRmsChanged(float f){} public void onBufferReceived(byte[] b){} public void onEndOfSpeech(){} public void onPartialResults(Bundle b){} public void onEvent(int t,Bundle b){}
    public void onError(int error){if(callListenId==id){callListenId=-1;postCall("speech",id,"");}}
    public void onResults(Bundle b){if(callListenId!=id)return;callListenId=-1;ArrayList<String> items=b.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION);postCall("speech",id,items==null||items.isEmpty()?"":items.get(0));}
   });
   Intent intent=new Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL,RecognizerIntent.LANGUAGE_MODEL_FREE_FORM).putExtra(RecognizerIntent.EXTRA_LANGUAGE,"en-IN").putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE,true);
   callRecognizer.startListening(intent);
  }catch(Exception e){postCall("speech",id,"");}
 }
 private void connectCall(){
  fallbackBar.setVisibility(View.VISIBLE);closeCallPort();try{
   WebMessagePort[] ports=web.createWebMessageChannel();callPort=ports[0];final WebMessagePort expected=callPort;
   expected.setWebMessageCallback(new WebMessagePort.WebMessageCallback(){public void onMessage(WebMessagePort p,WebMessage message){
    if(p!=callPort||!trackerUrl(web.getUrl()))return;try{String raw=message.getData();if(raw==null||raw.length()>16000)return;JSONObject j=new JSONObject(raw);String type=j.optString("type");int id=j.optInt("id",-1);
     if("uiReady".equals(type)){fallbackBar.setVisibility(View.GONE);JSONObject info=new JSONObject();info.put("type","nativeUi");info.put("actions",true);p.postMessage(new WebMessage(info.toString()));}
     else if("nativeAction".equals(type)&&hasWindowFocus()){String action=j.optString("action");if("timer".equals(action))timer();else if("detox".equals(action))startActivity(new Intent(MainActivity.this,DetoxActivity.class));else if("browser".equals(action))external(SITE);}
     else if("schedule".equals(type)){JSONArray rows=j.optJSONArray("rows");if(rows!=null)CallReceiver.update(MainActivity.this,j.optBoolean("enabled",false),rows,j.optString("coachName","Atomic Habit"));}
     else if("permission".equals(type)){if(Build.VERSION.SDK_INT>=33&&!TimerReceiver.canNotify(MainActivity.this))requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS},CALL_NOTIFY);else postNotificationStatus();}
     else if("stop".equals(type))stopCallVoice();
     else if("listen".equals(type)&&id>=0)listenCall(id);
     else if("speak".equals(type)&&id>=0){String text=j.optString("text");if(text.length()>3000||!hasWindowFocus()||!ttsReady){postCall("spoken",id,null);return;}stopCallVoice();
      tts.setOnUtteranceProgressListener(new UtteranceProgressListener(){public void onStart(String u){} public void onDone(String u){runOnUiThread(()->{if(callPort==expected)postCall("spoken",id,null);});}public void onError(String u){onDone(u);}});
      if(tts.speak(text,TextToSpeech.QUEUE_FLUSH,null,"coach-"+id)==TextToSpeech.ERROR)postCall("spoken",id,null);
     }
    }catch(Exception ignored){}
   }});
   web.postWebMessage(new WebMessage("atomic-habit-native-call-v1",new WebMessagePort[]{ports[1]}),Uri.parse(SITE));postNotificationStatus();
  }catch(Exception ignored){closeCallPort();}
 }
 @Override protected void onNewIntent(Intent i){super.onNewIntent(i);setIntent(i);if(i.getBooleanExtra("incoming_call",false)){CallReceiver.cancelNotification(this);web.loadUrl(SITE+"/?native=android&view=coach&incoming=1");}}
 @Override protected void onPause(){stopCallVoice();super.onPause();}
 @Override protected void onSaveInstanceState(Bundle out){web.saveState(out);super.onSaveInstanceState(out);}
 @Override public void onBackPressed(){if(web.canGoBack())web.goBack();else super.onBackPressed();}
 @Override protected void onDestroy(){if(fileChoice!=null)fileChoice.onReceiveValue(null);if(pendingMic!=null)pendingMic.deny();closeCallPort();if(tts!=null)tts.shutdown();if(web!=null)web.destroy();super.onDestroy();}
}
