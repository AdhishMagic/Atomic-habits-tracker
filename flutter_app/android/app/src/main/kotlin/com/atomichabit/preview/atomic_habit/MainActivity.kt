package com.atomichabit.preview.atomic_habit

import android.app.KeyguardManager
import android.app.NotificationManager
import android.content.Context
import android.media.AudioAttributes
import android.media.Ringtone
import android.media.RingtoneManager
import android.os.Build
import android.provider.Settings
import android.text.TextUtils
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var coachRingtone: Ringtone? = null
    private var callSpeech: CallSpeechRecognizer? = null

    private fun stopCoachRingtone() {
        coachRingtone?.stop()
        coachRingtone = null
    }

    override fun onPause() {
        callSpeech?.stopAll()
        stopCoachRingtone()
        super.onPause()
    }

    override fun onDestroy() {
        callSpeech?.dispose()
        callSpeech = null
        stopCoachRingtone()
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        callSpeech?.dispose()
        callSpeech = CallSpeechRecognizer(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CALL_CHANNEL)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "ring" -> {
                            stopCoachRingtone()
                            val uri = RingtoneManager.getActualDefaultRingtoneUri(
                                this, RingtoneManager.TYPE_RINGTONE
                            )
                            if (uri != null) {
                                coachRingtone = RingtoneManager.getRingtone(this, uri)
                                coachRingtone?.audioAttributes = AudioAttributes.Builder()
                                    .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                                    .build()
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                                    coachRingtone?.isLooping = true
                                }
                                coachRingtone?.play()
                            }
                            result.success(null)
                        }
                        "stop" -> { stopCoachRingtone(); result.success(null) }
                        else -> result.notImplemented()
                    }
                } catch (error: Exception) {
                    stopCoachRingtone()
                    result.error("ring_failed", error.message, null)
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, FOCUS_CHANNEL)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "start" -> {
                            val seconds = call.argument<Int>("seconds")
                                ?: throw IllegalArgumentException("Timer seconds are required.")
                            FocusTimer.start(this, seconds)
                            result.success(null)
                        }
                        "stop" -> {
                            FocusTimer.stop(this)
                            result.success(null)
                        }
                        "endTime" -> result.success(FocusTimer.endTime(this))
                        else -> result.notImplemented()
                    }
                } catch (error: Exception) {
                    result.error("focus_failed", error.message, null)
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CALLS_CHANNEL)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "canUseFullScreenIntent" -> {
                            val allowed =
                                Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE ||
                                    (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
                                        .canUseFullScreenIntent()
                            result.success(allowed)
                        }
                        "isDeviceLocked" -> {
                            val keyguard =
                                getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
                            result.success(keyguard.isKeyguardLocked)
                        }
                        else -> result.notImplemented()
                    }
                } catch (error: Exception) {
                    result.error("calls_failed", error.message, null)
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DETOX_CHANNEL)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "isAccessibilityEnabled" ->
                            result.success(isDetoxAccessibilityEnabled())
                        "openAccessibilitySettings" -> {
                            startActivity(DetoxPreferences.accessibilitySettingsIntent())
                            result.success(null)
                        }
                        "listApps" -> result.success(DetoxPreferences.launchableApps(this))
                        "start" -> {
                            val packages = call.argument<List<String>>("blockedPackages")
                                ?: emptyList()
                            val duration = call.argument<Int>("durationMinutes")
                                ?: throw IllegalArgumentException("Detox duration is required.")
                            require(packages.isNotEmpty()) { "Select at least one app." }
                            require(duration in 1..180) { "Invalid detox duration." }
                            require(isDetoxAccessibilityEnabled()) {
                                "Enable the optional Accessibility service first."
                            }
                            DetoxPreferences.startSession(this, packages, duration)
                            result.success(null)
                        }
                        "stop" -> {
                            DetoxPreferences.stop(this)
                            result.success(null)
                        }
                        "pause" -> {
                            DetoxPreferences.pause(this)
                            result.success(null)
                        }
                        "saveSchedule" -> {
                            val enabled = call.argument<Boolean>("enabled") ?: false
                            val start = call.argument<Int>("startMinute")
                                ?: throw IllegalArgumentException("Schedule start is required.")
                            val end = call.argument<Int>("endMinute")
                                ?: throw IllegalArgumentException("Schedule end is required.")
                            val packages = call.argument<List<String>>("blockedPackages")
                                ?: emptyList()
                            require(start in 0..1439 && end in 0..1439) {
                                "Schedule times must be within the day."
                            }
                            require(!enabled || start != end) {
                                "Choose different schedule start and end times."
                            }
                            require(!enabled || packages.isNotEmpty()) {
                                "Select at least one app for the schedule."
                            }
                            DetoxPreferences.saveSchedule(
                                this, enabled, start, end, packages
                            )
                            result.success(null)
                        }
                        "status" -> result.success(
                            DetoxPreferences.status(this, isDetoxAccessibilityEnabled())
                        )
                        else -> result.notImplemented()
                    }
                } catch (error: Exception) {
                    result.error("detox_failed", error.message, null)
                }
            }
    }

    private fun isDetoxAccessibilityEnabled(): Boolean {
        val enabledServices = Settings.Secure.getString(
            contentResolver,
            Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES
        ) ?: return false
        val expected = "${packageName}/${AtomicDetoxAccessibilityService::class.java.name}"
        val splitter = TextUtils.SimpleStringSplitter(':')
        splitter.setString(enabledServices)
        while (splitter.hasNext()) {
            if (splitter.next().equals(expected, ignoreCase = true)) return true
        }
        return false
    }

    companion object {
        private const val CALL_CHANNEL = "atomic_habit/call"
        private const val FOCUS_CHANNEL = "atomic_habit/focus"
        private const val CALLS_CHANNEL = "atomic_habit/calls"
        private const val DETOX_CHANNEL = "atomic_habit/detox"
    }
}
