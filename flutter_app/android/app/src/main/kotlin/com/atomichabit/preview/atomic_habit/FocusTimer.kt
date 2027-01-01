package com.atomichabit.preview.atomic_habit

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.Manifest
import android.content.Context
import android.content.Intent
import android.os.Build
import android.content.pm.PackageManager

internal object FocusTimer {
    private const val PREFS = "atomic_habit_focus"
    private const val END_TIME = "end_time"
    private const val CHANNEL_ID = "atomic_habit_focus"
    private const val NOTIFICATION_ID = 7001

    fun endTime(context: Context): Long? =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getLong(END_TIME, 0L)
            .takeIf { it > 0L }

    fun start(context: Context, seconds: Int) {
        require(seconds in 1..3600) { "Timer duration must be between 1 second and 1 hour." }
        val deadline = System.currentTimeMillis() + seconds * 1000L
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putLong(END_TIME, deadline)
            .apply()
        ensureChannel(context)
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.notify(NOTIFICATION_ID, countdownNotification(context, deadline))
        scheduleCompletion(context, deadline)
    }

    fun stop(context: Context) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .remove(END_TIME)
            .apply()
        val alarm = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        alarm.cancel(completionPendingIntent(context))
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.cancel(NOTIFICATION_ID)
    }

    fun onCompletionAlarm(context: Context) {
        val deadline = endTime(context) ?: return
        if (deadline > System.currentTimeMillis()) {
            scheduleCompletion(context, deadline)
            return
        }
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .remove(END_TIME)
            .apply()
        ensureChannel(context)
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (notificationsAllowed(context)) {
            manager.notify(NOTIFICATION_ID, completionNotification(context))
        }
    }

    fun restore(context: Context) {
        val deadline = endTime(context) ?: return
        if (deadline <= System.currentTimeMillis()) {
            onCompletionAlarm(context)
            return
        }
        if (!notificationsAllowed(context)) return
        ensureChannel(context)
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.notify(NOTIFICATION_ID, countdownNotification(context, deadline))
        scheduleCompletion(context, deadline)
    }

    private fun notificationsAllowed(context: Context): Boolean =
        Build.VERSION.SDK_INT < 33 ||
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED

    private fun scheduleCompletion(context: Context, deadline: Long) {
        val alarm = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pending = completionPendingIntent(context)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            alarm.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, deadline, pending)
        } else {
            alarm.set(AlarmManager.RTC_WAKEUP, deadline, pending)
        }
    }

    private fun completionPendingIntent(context: Context): PendingIntent {
        val intent = Intent(context, FocusCompletionReceiver::class.java)
        return PendingIntent.getBroadcast(
            context,
            NOTIFICATION_ID,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun openAppPendingIntent(context: Context): PendingIntent? {
        val intent = context.packageManager.getLaunchIntentForPackage(context.packageName)
            ?: return null
        return PendingIntent.getActivity(
            context,
            NOTIFICATION_ID,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun countdownNotification(context: Context, deadline: Long): Notification =
        notificationBuilder(context)
            .setContentTitle(context.getString(R.string.focus_notification_title))
            .setContentText(context.getString(R.string.focus_notification_running))
            .setWhen(deadline)
            .setUsesChronometer(true)
            .apply {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    setChronometerCountDown(true)
                }
            }
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(openAppPendingIntent(context))
            .build()

    private fun completionNotification(context: Context): Notification =
        notificationBuilder(context)
            .setContentTitle(context.getString(R.string.focus_notification_title))
            .setContentText(context.getString(R.string.focus_notification_complete))
            .setAutoCancel(true)
            .setContentIntent(openAppPendingIntent(context))
            .build()

    private fun notificationBuilder(context: Context): Notification.Builder {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        return builder
            .setSmallIcon(R.drawable.ic_stat_notification)
            .setCategory(Notification.CATEGORY_ALARM)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setShowWhen(true)
    }

    private fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            context.getString(R.string.focus_notification_channel),
            NotificationManager.IMPORTANCE_LOW
        ).apply {
            description = context.getString(R.string.focus_notification_description)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        }
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.createNotificationChannel(channel)
    }
}
