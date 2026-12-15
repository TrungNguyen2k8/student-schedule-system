package com.student.schedule

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.AccessibilityServiceInfo
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.provider.Settings
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityManager
import java.lang.ref.WeakReference

class ExamPowerAccessibilityService : AccessibilityService() {

    companion object {
        @Volatile
        private var instanceRef: WeakReference<ExamPowerAccessibilityService>? = null

        fun isRunning(): Boolean = instanceRef?.get() != null

        fun requestPowerDialog(): Boolean {
            val service = instanceRef?.get() ?: return false
            return try {
                service.performGlobalAction(GLOBAL_ACTION_POWER_DIALOG)
            } catch (_: Exception) {
                false
            }
        }

        fun isEnabled(context: Context): Boolean {
            if (isRunning()) return true
            return try {
                val target = ComponentName(context, ExamPowerAccessibilityService::class.java)
                val am =
                    context.getSystemService(Context.ACCESSIBILITY_SERVICE) as? AccessibilityManager
                val enabledServices =
                    am?.getEnabledAccessibilityServiceList(AccessibilityServiceInfo.FEEDBACK_ALL_MASK)
                if (enabledServices?.any { info ->
                        val svcInfo = info.resolveInfo?.serviceInfo
                        svcInfo != null &&
                            svcInfo.packageName == target.packageName &&
                            svcInfo.name == target.className
                    } == true
                ) {
                    return true
                }

                val enabled = Settings.Secure.getInt(
                    context.contentResolver,
                    Settings.Secure.ACCESSIBILITY_ENABLED,
                    0
                ) == 1
                if (!enabled) return false

                val flat = target.flattenToString()
                val shortFlat = target.flattenToShortString()
                val settingValue = Settings.Secure.getString(
                    context.contentResolver,
                    Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES
                ) ?: return false

                settingValue.split(':').any {
                    it.equals(flat, ignoreCase = true) || it.equals(shortFlat, ignoreCase = true)
                }
            } catch (_: Exception) {
                false
            }
        }
    }

    override fun onServiceConnected() {
        super.onServiceConnected()
        instanceRef = WeakReference(this)
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        // Privacy-strict: never inspect or process window content or events.
    }

    override fun onInterrupt() {
        // No-op.
    }

    override fun onUnbind(intent: Intent?): Boolean {
        if (instanceRef?.get() === this) {
            instanceRef = null
        }
        return super.onUnbind(intent)
    }

    override fun onDestroy() {
        if (instanceRef?.get() === this) {
            instanceRef = null
        }
        super.onDestroy()
    }
}
