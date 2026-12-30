package com.atomichabit.personal;
import android.content.*;
import java.util.*;

final class DetoxPrefs {
 static final String NAME="atomic_detox_local";
 static SharedPreferences get(Context c){return c.getSharedPreferences(NAME,Context.MODE_PRIVATE);}
 static Set<String> allowed(Context c){return new HashSet<>(get(c).getStringSet("allowed",Collections.emptySet()));}
 static boolean isActive(Context c){SharedPreferences p=get(c);Calendar now=Calendar.getInstance();int mins=now.get(Calendar.HOUR_OF_DAY)*60+now.get(Calendar.MINUTE);return DetoxPolicy.isActive(System.currentTimeMillis(),p.getLong("manualEnd",0),p.getLong("pauseUntil",0),p.getBoolean("scheduled",false),p.getInt("start",1140),p.getInt("end",1260),mins);}
 static void disableAll(Context c){get(c).edit().putBoolean("scheduled",false).putLong("manualEnd",0).putLong("pauseUntil",0).apply();}
 static void pause(Context c){get(c).edit().putLong("pauseUntil",System.currentTimeMillis()+15*60_000L).apply();}
}
