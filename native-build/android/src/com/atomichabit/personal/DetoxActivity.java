package com.atomichabit.personal;

import android.Manifest;
import android.app.*;
import android.content.*;
import android.content.pm.*;
import android.graphics.Color;
import android.os.*;
import android.provider.Settings;
import android.view.*;
import android.view.accessibility.AccessibilityManager;
import android.accessibilityservice.AccessibilityServiceInfo;
import android.widget.*;
import java.util.*;

public class DetoxActivity extends Activity {
 private TextView status,startLabel,endLabel,allowedLabel;
 private LinearLayout content;
 private boolean serviceEnabled(){
  try{AccessibilityManager m=(AccessibilityManager)getSystemService(ACCESSIBILITY_SERVICE);for(AccessibilityServiceInfo i:m.getEnabledAccessibilityServiceList(AccessibilityServiceInfo.FEEDBACK_ALL_MASK))if(i.getResolveInfo()!=null&&i.getResolveInfo().serviceInfo!=null&&getPackageName().equals(i.getResolveInfo().serviceInfo.packageName)&&i.getResolveInfo().serviceInfo.name.endsWith("DetoxService"))return true;}catch(Exception e){}return false;
 }
 private TextView label(String text,int size){TextView t=new TextView(this);t.setText(text);t.setTextSize(size);t.setTextColor(Color.rgb(235,242,255));t.setPadding(0,8,0,8);return t;}
 private void button(String text,Runnable action){Button b=new Button(this);b.setText(text);b.setAllCaps(false);b.setTextColor(Color.WHITE);b.setBackgroundTintList(android.content.res.ColorStateList.valueOf(Color.rgb(118,32,61)));b.setOnClickListener(v->action.run());content.addView(b,new LinearLayout.LayoutParams(-1,-2));}
 private void info(String text){content.addView(label(text,14));}
 @Override protected void onCreate(Bundle b){super.onCreate(b);ScrollView scroll=new ScrollView(this);content=new LinearLayout(this);content.setOrientation(LinearLayout.VERTICAL);content.setPadding(24,22,24,24);content.setBackgroundColor(Color.rgb(16,25,45));scroll.addView(content);
  content.setOnApplyWindowInsetsListener((v,i)->{if(Build.VERSION.SDK_INT>=30){android.graphics.Insets p=i.getInsets(WindowInsets.Type.systemBars());v.setPadding(24+p.left,22+p.top,24+p.right,24+p.bottom);}return i;});
  setContentView(scroll);content.addView(label("Digital detox",25));info("Optional personal focus mode. When enabled, user-installed, non-allowed apps return to Home during your focus period. Core system apps, phone, SMS, launcher, and settings stay available. No screen contents or app usage history are collected. The schedule is stored only on this device.");
  status=label("",16);content.addView(status);button("Open Accessibility settings",()->new AlertDialog.Builder(this).setTitle("Optional focus permission").setMessage("Android requires explicit Accessibility permission for foreground app restriction. Enable Atomic Habit Detox only if you trust this feature; you can turn it off at any time. If your device does not allow the permission, use the normal focus timer instead.").setNegativeButton("Cancel",null).setPositiveButton("Open settings",(d,w)->startActivity(new Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))).show());
  allowedLabel=label("",15);content.addView(allowedLabel);button("Choose allowed apps",()->chooseApps());
  startLabel=label("",15);content.addView(startLabel);button("Set daily start time",()->pick("start",1140));
  endLabel=label("",15);content.addView(endLabel);button("Set daily end time",()->pick("end",1260));
  button("Enable daily detox schedule",()->enable(false));button("Start 25-minute detox now",()->enable(true));
  button("Pause restrictions for 15 minutes",()->{DetoxPrefs.pause(this);refresh();});button("Stop all detox and disable schedule",()->{DetoxPrefs.disableAll(this);getSystemService(NotificationManager.class).cancel(220);refresh();});button("Back to tracker",()->finish());
  refresh();
 }
 @Override protected void onResume(){super.onResume();if(status!=null)refresh();}
 private String format(int m){return String.format(Locale.getDefault(),"%02d:%02d",m/60,m%60);}
 private void refresh(){SharedPreferences p=DetoxPrefs.get(this);boolean configured=p.getBoolean("scheduled",false),active=DetoxPrefs.isActive(this),enabled=serviceEnabled();
  status.setText("Permission: "+(enabled?"Enabled":"Not enabled")+"\nSchedule: "+(configured?"On":"Off")+"\nRestrictions: "+(enabled&&active?"Active":active?"Configured but permission unavailable":"Inactive"));
  startLabel.setText("Start: "+format(p.getInt("start",1140)));endLabel.setText("End: "+format(p.getInt("end",1260)));allowedLabel.setText("Allowed user apps: "+DetoxPrefs.allowed(this).size()+" (plus system and safety apps)");
 }
 private void pick(String key,int fallback){int v=DetoxPrefs.get(this).getInt(key,fallback);new TimePickerDialog(this,(t,h,m)->{DetoxPrefs.get(this).edit().putInt(key,h*60+m).apply();refresh();},v/60,v%60,true).show();}
 private void chooseApps(){
  PackageManager pm=getPackageManager();Intent i=new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER);Map<String,String> apps=new TreeMap<>();
  for(ResolveInfo r:pm.queryIntentActivities(i,0)){if(r.activityInfo==null)continue;String pkg=r.activityInfo.packageName;if(pkg.equals(getPackageName()))continue;ApplicationInfo a=r.activityInfo.applicationInfo;if(a!=null&&(a.flags&(ApplicationInfo.FLAG_SYSTEM|ApplicationInfo.FLAG_UPDATED_SYSTEM_APP))!=0)continue;apps.put(pkg,r.loadLabel(pm).toString());}
  ArrayList<String> pkgs=new ArrayList<>(apps.keySet());pkgs.sort(Comparator.comparing(apps::get,String.CASE_INSENSITIVE_ORDER));if(pkgs.isEmpty()){Toast.makeText(this,"No selectable user apps found.",Toast.LENGTH_LONG).show();return;}
  Set<String> allowed=DetoxPrefs.allowed(this);String[] names=new String[pkgs.size()];boolean[] selected=new boolean[pkgs.size()];
  for(int j=0;j<pkgs.size();j++){names[j]=apps.get(pkgs.get(j));selected[j]=allowed.contains(pkgs.get(j));}
  new AlertDialog.Builder(this).setTitle("Apps allowed during focus").setMultiChoiceItems(names,selected,(d,w,c)->selected[w]=c).setNegativeButton("Cancel",null).setPositiveButton("Save",(d,w)->{Set<String> next=new HashSet<>();for(int j=0;j<selected.length;j++)if(selected[j])next.add(pkgs.get(j));DetoxPrefs.get(this).edit().putStringSet("allowed",next).apply();refresh();}).show();
 }
 private void enable(boolean manual){
  if(!serviceEnabled()){Toast.makeText(this,"Enable Atomic Habit Detox in Android Accessibility settings first.",Toast.LENGTH_LONG).show();return;}
  SharedPreferences p=DetoxPrefs.get(this);if(!manual&&p.getInt("start",1140)==p.getInt("end",1260)){Toast.makeText(this,"Start and end times must differ.",Toast.LENGTH_LONG).show();return;}
  new AlertDialog.Builder(this).setTitle(manual?"Start 25-minute detox?":"Enable daily scheduled detox?").setMessage("During focus, non-allowed user apps return to Home. Core system and safety apps are exempt. Stop immediately from this screen or the Stop detox notification.").setNegativeButton("Cancel",null).setPositiveButton("Enable",(d,w)->{
   SharedPreferences.Editor e=p.edit().putLong("pauseUntil",0);if(manual)e.putLong("manualEnd",System.currentTimeMillis()+25*60_000L);else e.putBoolean("scheduled",true);e.apply();
   if(Build.VERSION.SDK_INT>=33&&checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED)requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS},555);
   refresh();
  }).show();
 }
}
