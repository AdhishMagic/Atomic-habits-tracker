package com.atomichabit.preview.atomic_habit

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class FocusCompletionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED) {
            FocusTimer.restore(context)
        } else {
            FocusTimer.onCompletionAlarm(context)
        }
    }
}
