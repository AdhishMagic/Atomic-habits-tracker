package com.atomichabit.personal;
import android.app.*;
import android.content.*;
import android.media.*;
import android.os.*;
import org.json.*;
import java.util.*;

public class CallReceiver extends BroadcastReceiver {
 static final String CH="atomic_coach_call", PREF="atomic_coach_calls", DISMISS="com.atomichabit.personal.DISMISS_CALL";
 static final int ID=310;
 static android.content.SharedPreferences prefs(Context c){return c.getSharedPreferences(PREF,Context.MODE_PRIVATE);}
 static PendingIntent alarm(Context c){return PendingIntent.getBroadcast(c,301,new Intent(c,CallReceiver.class),PendingIntent.FLAG_UPDATE_CURRENT|PendingIntent.FLAG_IMMUTABLE);}
 static void channel(Context c){
  NotificationChannel ch=new NotificationChannel(CH,"Accountability calls",NotificationManager.IMPORTANCE_HIGH);
  ch.setDescription("Missed-task coaching calls. Answer to open your private coach.");
  ch.setSound(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION),new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_NOTIFICATION_EVENT).build());
  ch.enableVibration(true);ch.setLockscreenVisibility(Notification.VISIBILITY_PRIVATE);
  c.getSystemService(NotificationManager.class).createNotificationChannel(ch);
 }
 static synchronized void update(Context c,boolean enabled,JSONArray rows,String coachName){
  if(rows.length()>64)return;
  JSONArray valid=new JSONArray();long now=System.currentTimeMillis();
  for(int i=0;i<rows.length();i++){JSONObject row=rows.optJSONObject(i);if(row==null)continue;String k=row.optString("key");long at=row.optLong("at",0);if(k.matches("[a-f0-9-]{1,64}@[0-9T:-]{16,25}")&&at>=now-86400000L&&at<=now+30L*86400000L)valid.put(row);}
  String safe=coachName==null?"":coachName.replaceAll("[\\p{Cntrl}\\p{Cf}]","").trim();if(safe.isEmpty()||safe.length()>40)safe="Atomic Habit";prefs(c).edit().putBoolean("enabled",enabled).putString("rows",valid.toString()).putString("coachName",safe).apply();
  if(!enabled)c.getSystemService(NotificationManager.class).cancel(ID);
  schedule(c);
 }
 static boolean seen(Context c,String key){return prefs(c).getLong("seen:"+key,0)>0;}
 static JSONArray rows(Context c){try{return new JSONArray(prefs(c).getString("rows","[]"));}catch(Exception e){return new JSONArray();}}
 static JSONObject next(Context c){if(!prefs(c).getBoolean("enabled",false))return null;JSONArray rows=rows(c);JSONObject best=null;long now=System.currentTimeMillis();
  for(int i=0;i<rows.length();i++){JSONObject r=rows.optJSONObject(i);if(r==null||seen(c,r.optString("key"))||r.optLong("at")<now-86400000L)continue;if(best==null||r.optLong("at")<best.optLong("at"))best=r;}return best;
 }
 static void schedule(Context c){AlarmManager a=c.getSystemService(AlarmManager.class);a.cancel(alarm(c));
  JSONObject r=next(c);if(r!=null)a.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,Math.max(System.currentTimeMillis()+1000,r.optLong("at")),alarm(c));
  android.content.SharedPreferences.Editor ed=prefs(c).edit();long cutoff=System.currentTimeMillis()-32L*86400000L;
  for(Map.Entry<String,?> x:prefs(c).getAll().entrySet())if(x.getKey().startsWith("seen:")&&x.getValue() instanceof Long&&((Long)x.getValue())<cutoff)ed.remove(x.getKey());ed.apply();
 }
 static void cancelNotification(Context c){c.getSystemService(NotificationManager.class).cancel(ID);}
 @Override public void onReceive(Context c,Intent i){
  if(DISMISS.equals(i.getAction())){cancelNotification(c);return;}
  JSONObject r=next(c);if(r==null)return;
  long now=System.currentTimeMillis();if(r.optLong("at")>now+1000){schedule(c);return;}
  if(!TimerReceiver.canNotify(c)){return;} // resume only when owner enables notifications and syncs
  channel(c);
  android.content.SharedPreferences.Editor ed=prefs(c).edit();
  JSONArray all=rows(c);for(int j=0;j<all.length();j++){JSONObject row=all.optJSONObject(j);if(row!=null&&row.optLong("at")<=now+1000&&row.optLong("at")>=now-86400000L)ed.putLong("seen:"+row.optString("key"),now);}ed.apply();
  Intent open=new Intent(c,MainActivity.class).putExtra("incoming_call",true).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP|Intent.FLAG_ACTIVITY_SINGLE_TOP);
  PendingIntent answer=PendingIntent.getActivity(c,302,open,PendingIntent.FLAG_UPDATE_CURRENT|PendingIntent.FLAG_IMMUTABLE);
  PendingIntent decline=PendingIntent.getBroadcast(c,303,new Intent(c,CallReceiver.class).setAction(DISMISS),PendingIntent.FLAG_UPDATE_CURRENT|PendingIntent.FLAG_IMMUTABLE);
  Notification n=new Notification.Builder(c,CH).setSmallIcon(android.R.drawable.ic_menu_call).setContentTitle(prefs(c).getString("coachName","Atomic Habit")+" is calling").setContentText("Time for a private accountability check-in").setColor(0xffe02d49).setCategory(Notification.CATEGORY_REMINDER).setContentIntent(answer).setAutoCancel(true).setTimeoutAfter(60000).setVisibility(Notification.VISIBILITY_PRIVATE).addAction(new Notification.Action.Builder(android.R.drawable.ic_menu_call,"Answer",answer).build()).addAction(new Notification.Action.Builder(android.R.drawable.ic_menu_close_clear_cancel,"Decline",decline).build()).build();
  c.getSystemService(NotificationManager.class).notify(ID,n);schedule(c);
 }
}
