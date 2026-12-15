package com.student.schedule

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build

object AlarmSchedulerHelper {

    const val CHANNEL_TIER1_ID = "tier1_class_reminders"
    const val CHANNEL_TIER2_ID = "tier2_urgent_alarms"

    const val EXTRA_ALARM_ID = "extra_alarm_id"
    const val EXTRA_SCHEDULE_ID = "extra_schedule_id"
    const val EXTRA_WEEK = "extra_week"
    const val EXTRA_SUBJECT_NAME = "extra_subject_name"
    const val EXTRA_COURSE_CODE = "extra_course_code"
    const val EXTRA_ROOM = "extra_room"
    const val EXTRA_CLASS_TIME = "extra_class_time"
    const val EXTRA_CLASS_START_MILLIS = "extra_class_start_millis"
    const val EXTRA_ESCALATION_DELAY_MIN = "extra_escalation_delay_min"

    fun tier1RequestCode(alarmId: Int): Int = (alarmId and 0x07FFFFFF) * 10 + 1
    fun tier2RequestCode(alarmId: Int): Int = (alarmId and 0x07FFFFFF) * 10 + 2
    fun ackRequestCode(alarmId: Int): Int = (alarmId and 0x07FFFFFF) * 10 + 3
    fun tier1NotificationId(alarmId: Int): Int = (alarmId and 0x07FFFFFF) * 10 + 1

    fun ensureNotificationChannels(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        if (nm.getNotificationChannel(CHANNEL_TIER1_ID) == null) {
            val tier1 = NotificationChannel(
                CHANNEL_TIER1_ID,
                "Class Reminders (Tier 1)",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Pre-class reminder with 10-minute acknowledgement window"
                enableVibration(true)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
            nm.createNotificationChannel(tier1)
        }

        if (nm.getNotificationChannel(CHANNEL_TIER2_ID) == null) {
            val tier2 = NotificationChannel(
                CHANNEL_TIER2_ID,
                "Urgent Class Alarms (Tier 2)",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Full-screen ringing alarm when Tier 1 reminder is not acknowledged"
                setSound(null, null)
                enableVibration(false)
                setBypassDnd(true)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
            nm.createNotificationChannel(tier2)
        }
    }

    fun scheduleTwoTierAlarm(context: Context, record: AlarmRecord) {
        ensureNotificationChannels(context)
        AlarmStore.save(context, record)
        scheduleTier1(context, record)
    }

    fun replaceAllAlarms(context: Context, records: List<AlarmRecord>) {
        ensureNotificationChannels(context)
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val existing = AlarmStore.getAll(context)
        existing.forEach { cancelAlarmIntentsOnly(context, alarmManager, nm, it.alarmId) }
        AlarmStore.replaceAll(context, records)
        records.forEach { scheduleTier1(context, it) }
    }

    fun scheduleTier1(context: Context, record: AlarmRecord) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val intent = Intent(context, Tier1AlarmReceiver::class.java).apply {
            putExtrasFromRecord(this, record)
        }
        val pendingIntent = PendingIntent.getBroadcast(
            context,
            tier1RequestCode(record.alarmId),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        scheduleAlarmClock(context, alarmManager, record.tier1AtMillis, pendingIntent)
    }

    fun scheduleTier2(context: Context, record: AlarmRecord, triggerAtMillis: Long) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val intent = Intent(context, Tier2AlarmReceiver::class.java).apply {
            putExtrasFromRecord(this, record)
        }
        val pendingIntent = PendingIntent.getBroadcast(
            context,
            tier2RequestCode(record.alarmId),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        scheduleAlarmClock(context, alarmManager, triggerAtMillis, pendingIntent)
    }

    private fun cancelAlarmIntentsOnly(
        context: Context,
        alarmManager: AlarmManager,
        nm: NotificationManager,
        alarmId: Int
    ) {
        val tier1Intent = Intent(context, Tier1AlarmReceiver::class.java)
        val tier1Pending = PendingIntent.getBroadcast(
            context,
            tier1RequestCode(alarmId),
            tier1Intent,
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
        )
        if (tier1Pending != null) {
            alarmManager.cancel(tier1Pending)
            tier1Pending.cancel()
        }

        val tier2Intent = Intent(context, Tier2AlarmReceiver::class.java)
        val tier2Pending = PendingIntent.getBroadcast(
            context,
            tier2RequestCode(alarmId),
            tier2Intent,
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
        )
        if (tier2Pending != null) {
            alarmManager.cancel(tier2Pending)
            tier2Pending.cancel()
        }

        nm.cancel(tier1NotificationId(alarmId))
    }

    fun cancelAlarm(context: Context, alarmId: Int) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        cancelAlarmIntentsOnly(context, alarmManager, nm, alarmId)
        AlarmStore.remove(context, alarmId)
    }

    fun cancelTier2(context: Context, alarmId: Int) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val tier2Intent = Intent(context, Tier2AlarmReceiver::class.java)
        val tier2Pending = PendingIntent.getBroadcast(
            context,
            tier2RequestCode(alarmId),
            tier2Intent,
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
        )
        if (tier2Pending != null) {
            alarmManager.cancel(tier2Pending)
            tier2Pending.cancel()
        }
    }

    fun cancelAllAlarms(context: Context) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val records = AlarmStore.getAll(context)
        records.forEach { cancelAlarmIntentsOnly(context, alarmManager, nm, it.alarmId) }
        AlarmStore.clearAll(context)
    }

    private fun scheduleAlarmClock(
        context: Context,
        alarmManager: AlarmManager,
        triggerAtMillis: Long,
        operation: PendingIntent
    ) {
        val showIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val showPending = PendingIntent.getActivity(
            context,
            0,
            showIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val safeTrigger = maxOf(triggerAtMillis, System.currentTimeMillis() + 500L)
        val clockInfo = AlarmManager.AlarmClockInfo(safeTrigger, showPending)
        try {
            alarmManager.setAlarmClock(clockInfo, operation)
        } catch (_: SecurityException) {
            // Fallback if exact alarm permission was revoked by user
            alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, safeTrigger, operation)
        }
    }

    fun putExtrasFromRecord(intent: Intent, record: AlarmRecord) {
        intent.putExtra(EXTRA_ALARM_ID, record.alarmId)
        intent.putExtra(EXTRA_SCHEDULE_ID, record.scheduleId)
        intent.putExtra(EXTRA_WEEK, record.week)
        intent.putExtra(EXTRA_SUBJECT_NAME, record.subjectName)
        intent.putExtra(EXTRA_COURSE_CODE, record.courseCode)
        intent.putExtra(EXTRA_ROOM, record.room)
        intent.putExtra(EXTRA_CLASS_TIME, record.classTimeText)
        intent.putExtra(EXTRA_CLASS_START_MILLIS, record.classStartMillis)
        intent.putExtra(EXTRA_ESCALATION_DELAY_MIN, record.escalationDelayMinutes)
    }
}
