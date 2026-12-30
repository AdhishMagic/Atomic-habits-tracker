package com.atomichabit.personal;

import android.Manifest;
import android.accessibilityservice.AccessibilityService;
import android.app.*;
import android.content.*;
import android.content.pm.*;
import android.os.*;
import android.telecom.TelecomManager;
import android.provider.Telephony;
import android.view.accessibility.AccessibilityEvent;
import android.widget.Toast;
import java.util.*;

public class DetoxService extends AccessibilityService {
 private final Handler handler=new Handler(Looper.getMainLooper());
 private String currentPackage=null;private long lastRedirect=0;
 private boolean shown=false;
 private final Runnable periodic=new Runnable(){public void run(){check();handler.postDelayed(this,20_000);}};
 @Override protected void onServiceConnected(){super.onServiceConnected();handler.removeCallbacks(periodic);handler.post(periodic);}
 @Override public void onAccessibilityEvent(AccessibilityEvent event){
  if(event.getEventType()!=AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED||event.getPackageName()==null)return;
  currentPackage=event.getPackageName().toString();check();
 }
 // Only compare foreground package names in memory. Never access node content,
 // record histories, inspect other apps' data or send app information off device.
 private boolean blockable(String pkg){
  if(pkg==null||pkg.equals(getPackageName())||pkg.startsWith("com.android.")||pkg.equals("android"))return false;
  try{
   PackageManager pm=getPackageManager();
   ApplicationInfo ai=pm.getApplicationInfo(pkg,0);
   if((ai.flags&(ApplicationInfo.FLAG_SYSTEM|ApplicationInfo.FLAG_UPDATED_SYSTEM_APP))!=0)return false;
   Intent home=new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME);
   for(ResolveInfo r:pm.queryIntentActivities(home,0))if(r.activityInfo!=null&&pkg.equals(r.activityInfo.packageName))return false;
   TelecomManager tm=getSystemService(TelecomManager.class);
   if(tm!=null&&pkg.equals(tm.getDefaultDialerPackage()))return false;
   if(pkg.equals(Telephony.Sms.getDefaultSmsPackage(this)))return false;
   // Fail open for unknown, background, emergency, and non-launcher packages.
   Intent launcher=new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER).setPackage(pkg);
   if(pm.queryIntentActivities(launcher,0).isEmpty())return false;
   return !DetoxPrefs.allowed(this).contains(pkg);
  }catch(Exception e){return false;}
 }
 private void check(){
  boolean active=DetoxPrefs.isActive(this);updateNotification(active);
  if(!active||currentPackage==null||!blockable(currentPackage))return;
  long now=SystemClock.elapsedRealtime();if(now-lastRedirect<1500)return;
  lastRedirect=now;
  // User-controlled focus mode: return to launcher, never lock the phone.
  if(performGlobalAction(GLOBAL_ACTION_HOME))Toast.makeText(this,"Atomic Habit focus is active. Open Atomic Habit to stop.",Toast.LENGTH_SHORT).show();
  currentPackage=null;
 }
 private void updateNotification(boolean active){
  NotificationManager nm=getSystemService(NotificationManager.class);
  if(!active){if(shown)nm.cancel(220);shown=false;return;}
  if(shown||Build.VERSION.SDK_INT>=33&&checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED)return;
  nm.createNotificationChannel(new NotificationChannel("atomic_detox","Detox focus",NotificationManager.IMPORTANCE_LOW));
  PendingIntent stop=PendingIntent.getBroadcast(this,220,new Intent(this,DetoxStopReceiver.class),PendingIntent.FLAG_UPDATE_CURRENT|PendingIntent.FLAG_IMMUTABLE);
  PendingIntent open=PendingIntent.getActivity(this,221,new Intent(this,DetoxActivity.class),PendingIntent.FLAG_UPDATE_CURRENT|PendingIntent.FLAG_IMMUTABLE);
  Notification n=new Notification.Builder(this,"atomic_detox").setSmallIcon(android.R.drawable.ic_lock_idle_alarm).setContentTitle("Atomic Habit focus")
    .setContentText("Scheduled or manual detox is active. You can stop at any time.").setContentIntent(open).setOngoing(true).setVisibility(Notification.VISIBILITY_PRIVATE)
    .addAction(new Notification.Action.Builder(null,"Stop detox",stop).build()).build();
  nm.notify(220,n);shown=true;
 }
 @Override public void onInterrupt(){currentPackage=null;}
 @Override public void onDestroy(){handler.removeCallbacks(periodic);getSystemService(NotificationManager.class).cancel(220);super.onDestroy();}
}
