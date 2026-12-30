package com.atomichabit.personal;
import android.app.NotificationManager;
import android.content.*;
public class DetoxStopReceiver extends BroadcastReceiver {
 @Override public void onReceive(Context c,Intent i){DetoxPrefs.disableAll(c);c.getSystemService(NotificationManager.class).cancel(220);}
}
