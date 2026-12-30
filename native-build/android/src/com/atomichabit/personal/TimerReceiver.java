package com.atomichabit.personal;

import android.Manifest;
import android.app.*;
import android.content.*;
import android.content.pm.PackageManager;
import android.os.*;

public class TimerReceiver extends BroadcastReceiver {
 static final String CHANNEL="atomic_focus", FINISHED="atomic_focus_finished", PREF="atomic_native_focus";
 static final int ONGOING_ID=210,FINISHED_ID=211;
 static boolean canNotify(Context c){return Build.VERSION.SDK_INT<33||c.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)==PackageManager.PERMISSION_GRANTED;}
 static void channels(Context c){NotificationManager m=c.getSystemService(NotificationManager.class);
  m.createNotificationChannel(new NotificationChannel(CHANNEL,"Focus countdown",NotificationManager.IMPORTANCE_LOW));
  m.createNotificationChannel(new NotificationChannel(FINISHED,"Focus complete",NotificationManager.IMPORTANCE_DEFAULT));}
 static PendingIntent alarm(Context c){return PendingIntent.getBroadcast(c,77,new Intent(c,TimerReceiver.class),PendingIntent.FLAG_UPDATE_CURRENT|PendingIntent.FLAG_IMMUTABLE);}
 static PendingIntent openApp(Context c){return PendingIntent.getActivity(c,78,new Intent(c,MainActivity.class),PendingIntent.FLAG_UPDATE_CURRENT|PendingIntent.FLAG_IMMUTABLE);}
 static long end(Context c){return c.getSharedPreferences(PREF,Context.MODE_PRIVATE).getLong("end",0);}
 static void start(Context c,int minutes){
  cancel(c);long end=System.currentTimeMillis()+minutes*60_000L;c.getSharedPreferences(PREF,Context.MODE_PRIVATE).edit().putLong("end",end).apply();
  channels(c);c.getSystemService(AlarmManager.class).setAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP,SystemClock.elapsedRealtime()+minutes*60_000L,alarm(c));
  if(canNotify(c)){Notification n=new Notification.Builder(c,CHANNEL).setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
    .setContentTitle("Atomic Habit · Focus session").setContentText("Countdown in progress").setWhen(end).setShowWhen(true).setUsesChronometer(true).setChronometerCountDown(true)
    .setOngoing(true).setOnlyAlertOnce(true).setVisibility(Notification.VISIBILITY_PRIVATE).setContentIntent(openApp(c)).build();
   c.getSystemService(NotificationManager.class).notify(ONGOING_ID,n);}
 }
 static void cancel(Context c){c.getSystemService(AlarmManager.class).cancel(alarm(c));c.getSharedPreferences(PREF,Context.MODE_PRIVATE).edit().remove("end").apply();c.getSystemService(NotificationManager.class).cancel(ONGOING_ID);}
 @Override public void onReceive(Context c,Intent i){long deadline=end(c);if(deadline==0||deadline>System.currentTimeMillis()+1000)return;cancel(c);channels(c);
  if(canNotify(c))c.getSystemService(NotificationManager.class).notify(FINISHED_ID,new Notification.Builder(c,FINISHED).setSmallIcon(android.R.drawable.ic_lock_idle_alarm).setContentTitle("Focus session finished").setContentText("Take a short break, then update your tracker.").setContentIntent(openApp(c)).setAutoCancel(true).setVisibility(Notification.VISIBILITY_PRIVATE).build());}
}
