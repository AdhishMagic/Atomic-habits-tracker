package com.atomichabit.preview.atomic_habit

import android.accessibilityservice.AccessibilityService
import android.view.accessibility.AccessibilityEvent

class AtomicDetoxAccessibilityService : AccessibilityService() {
    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (event?.eventType != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) return
        val foregroundPackage = event.packageName?.toString() ?: return
        if (DetoxPreferences.isBlocking(this, foregroundPackage)) {
            performGlobalAction(GLOBAL_ACTION_HOME)
        }
    }

    override fun onInterrupt() = Unit
}
