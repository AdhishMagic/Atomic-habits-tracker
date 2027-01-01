package com.atomichabit.preview.atomic_habit

import android.content.Context
import android.content.Intent
import android.provider.Settings

internal object DetoxPreferences {
    private const val PREFS = "atomic_habit_detox"
    private const val BLOCKED_PACKAGES = "blocked_packages"
    private const val SESSION_END = "session_end"
    private const val PAUSED_UNTIL = "paused_until"
    private const val SCHEDULE_ENABLED = "schedule_enabled"
    private const val SCHEDULE_START = "schedule_start"
    private const val SCHEDULE_END = "schedule_end"
    @Volatile
    private var protectedPackageCache: Set<String>? = null

    fun accessibilitySettingsIntent(): Intent =
        Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)

    fun launchableApps(context: Context): List<Map<String, String>> {
        val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        val packageManager = context.packageManager
        val protectedPackages = protectedPackages(context)
        return packageManager.queryIntentActivities(intent, 0)
            .mapNotNull { result ->
                val info = result.activityInfo ?: return@mapNotNull null
                if (info.packageName in protectedPackages ||
                    !info.applicationInfo.enabled
                ) {
                    return@mapNotNull null
                }
                mapOf(
                    "packageName" to info.packageName,
                    "label" to result.loadLabel(packageManager).toString()
                )
            }
            .distinctBy { it["packageName"] }
            .sortedBy { it["label"]?.lowercase() }
    }

    fun startSession(context: Context, packages: List<String>, durationMinutes: Int) {
        val now = System.currentTimeMillis()
        preferences(context).edit()
            .putStringSet(BLOCKED_PACKAGES, packages.toSet())
            .putLong(SESSION_END, now + durationMinutes * 60_000L)
            .putLong(PAUSED_UNTIL, 0L)
            .apply()
    }

    fun stop(context: Context) {
        preferences(context).edit()
            .putLong(SESSION_END, 0L)
            .putLong(PAUSED_UNTIL, 0L)
            .putBoolean(SCHEDULE_ENABLED, false)
            .apply()
    }

    fun pause(context: Context) {
        preferences(context).edit()
            .putLong(PAUSED_UNTIL, System.currentTimeMillis() + 15 * 60_000L)
            .apply()
    }

    fun saveSchedule(
        context: Context,
        enabled: Boolean,
        startMinute: Int,
        endMinute: Int,
        packages: List<String>
    ) {
        preferences(context).edit()
            .putBoolean(SCHEDULE_ENABLED, enabled)
            .putInt(SCHEDULE_START, startMinute)
            .putInt(SCHEDULE_END, endMinute)
            .putStringSet(BLOCKED_PACKAGES, packages.toSet())
            .apply()
    }

    fun status(context: Context, accessibilityEnabled: Boolean): Map<String, Any> {
        val prefs = preferences(context)
        val now = System.currentTimeMillis()
        val blocked = prefs.getStringSet(BLOCKED_PACKAGES, emptySet()).orEmpty()
        return mapOf(
            "accessibilityEnabled" to accessibilityEnabled,
            "active" to (
                accessibilityEnabled &&
                    blocked.isNotEmpty() &&
                    now >= prefs.getLong(PAUSED_UNTIL, 0L) &&
                    (prefs.getLong(SESSION_END, 0L) > now || isScheduled(prefs, now))
                ),
            "sessionActive" to (prefs.getLong(SESSION_END, 0L) > now),
            "paused" to (now < prefs.getLong(PAUSED_UNTIL, 0L)),
            "scheduleActive" to isScheduled(prefs, now),
            "blockedPackages" to blocked.toList(),
            "scheduled" to prefs.getBoolean(SCHEDULE_ENABLED, false),
            "startMinute" to prefs.getInt(SCHEDULE_START, 19 * 60),
            "endMinute" to prefs.getInt(SCHEDULE_END, 21 * 60)
        )
    }

    internal fun isBlocking(context: Context, packageName: String): Boolean {
        if (packageName in protectedPackages(context)) return false
        val prefs = preferences(context)
        val now = System.currentTimeMillis()
        if (now < prefs.getLong(PAUSED_UNTIL, 0L)) return false
        val blocked = prefs.getStringSet(BLOCKED_PACKAGES, emptySet()).orEmpty()
        if (packageName !in blocked) return false
        return prefs.getLong(SESSION_END, 0L) > now || isScheduled(prefs, now)
    }

    private fun isScheduled(
        prefs: android.content.SharedPreferences,
        nowMillis: Long
    ): Boolean {
        if (!prefs.getBoolean(SCHEDULE_ENABLED, false)) return false
        val calendar = java.util.Calendar.getInstance().apply { timeInMillis = nowMillis }
        val minute = calendar.get(java.util.Calendar.HOUR_OF_DAY) * 60 +
            calendar.get(java.util.Calendar.MINUTE)
        val start = prefs.getInt(SCHEDULE_START, 19 * 60)
        val end = prefs.getInt(SCHEDULE_END, 21 * 60)
        return if (start < end) minute in start until end
        else minute >= start || minute < end
    }

    private fun protectedPackages(context: Context): Set<String> {
        protectedPackageCache?.let { return it }
        val packageManager = context.packageManager
        val homePackages = packageManager.queryIntentActivities(
            Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME), 0
        ).mapNotNull { it.activityInfo?.packageName }
        val settingsPackage = packageManager
            .resolveActivity(Intent(Settings.ACTION_SETTINGS), 0)
            ?.activityInfo?.packageName
        val dialerPackage = packageManager
            .resolveActivity(Intent(Intent.ACTION_DIAL), 0)
            ?.activityInfo?.packageName
        return (homePackages + listOfNotNull(
            context.packageName,
            settingsPackage,
            dialerPackage
        )).toSet().also { protectedPackageCache = it }
    }

    private fun preferences(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
}
