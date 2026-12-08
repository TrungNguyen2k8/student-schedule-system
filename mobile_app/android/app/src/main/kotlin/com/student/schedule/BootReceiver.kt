package com.student.schedule

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        if (
            action != Intent.ACTION_BOOT_COMPLETED &&
            action != "android.intent.action.LOCKED_BOOT_COMPLETED" &&
            action != Intent.ACTION_MY_PACKAGE_REPLACED
        ) {
            return
        }

        val records = try {
            AlarmStore.getAll(context)
        } catch (_: IllegalStateException) {
            // Credential-encrypted SharedPreferences unavailable during Direct Boot before unlock
            return
        }

        val now = System.currentTimeMillis()
        AlarmSchedulerHelper.ensureNotificationChannels(context)

        for (record in records) {
            if (record.acknowledged) {
                if (record.classStartMillis <= now) {
                    AlarmStore.remove(context, record.alarmId)
                }
                continue
            }

            when {
                !record.tier1Fired && record.tier1AtMillis > now -> {
                    AlarmSchedulerHelper.scheduleTier1(context, record)
                }
                record.tier2AtMillis > now -> {
                    AlarmSchedulerHelper.scheduleTier2(context, record, record.tier2AtMillis)
                }
                record.classStartMillis > now -> {
                    // Escalation window elapsed while device was off, trigger Tier 2 shortly
                    AlarmSchedulerHelper.scheduleTier2(context, record, now + 2000L)
                }
                else -> {
                    AlarmStore.remove(context, record.alarmId)
                }
            }
        }
    }
}
