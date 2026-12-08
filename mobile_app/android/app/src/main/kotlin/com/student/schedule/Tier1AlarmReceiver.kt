package com.student.schedule

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat

class Tier1AlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val alarmId = intent.getIntExtra(AlarmSchedulerHelper.EXTRA_ALARM_ID, -1)
        if (alarmId <= 0) return

        val stored = AlarmStore.get(context, alarmId)
        if (stored != null && stored.acknowledged) {
            return
        }

        val subjectName = intent.getStringExtra(AlarmSchedulerHelper.EXTRA_SUBJECT_NAME)
            ?: stored?.subjectName ?: "Upcoming Class"
        val room = intent.getStringExtra(AlarmSchedulerHelper.EXTRA_ROOM)
            ?: stored?.room ?: ""
        val classTime = intent.getStringExtra(AlarmSchedulerHelper.EXTRA_CLASS_TIME)
            ?: stored?.classTimeText ?: ""
        val escalationMinutes = intent.getIntExtra(
            AlarmSchedulerHelper.EXTRA_ESCALATION_DELAY_MIN,
            stored?.escalationDelayMinutes ?: 10
        )

        AlarmSchedulerHelper.ensureNotificationChannels(context)

        val ackIntent = Intent(context, AcknowledgeReceiver::class.java).apply {
            putExtra(AlarmSchedulerHelper.EXTRA_ALARM_ID, alarmId)
        }
        val ackPending = PendingIntent.getBroadcast(
            context,
            AlarmSchedulerHelper.ackRequestCode(alarmId),
            ackIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val openAppIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val openAppPending = PendingIntent.getActivity(
            context,
            AlarmSchedulerHelper.tier1RequestCode(alarmId),
            openAppIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val roomPart = if (room.isNotBlank()) "Room $room • " else ""
        val contentText = "$roomPart$classTime — Tap Acknowledge within $escalationMinutes min"

        val notification = NotificationCompat.Builder(context, AlarmSchedulerHelper.CHANNEL_TIER1_ID)
            .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle("Upcoming: $subjectName")
            .setContentText(contentText)
            .setStyle(NotificationCompat.BigTextStyle().bigText(contentText))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setContentIntent(openAppPending)
            .addAction(
                android.R.drawable.ic_menu_close_clear_cancel,
                "Acknowledge / Dismiss Alarm",
                ackPending
            )
            .setAutoCancel(false)
            .build()

        try {
            NotificationManagerCompat.from(context)
                .notify(AlarmSchedulerHelper.tier1NotificationId(alarmId), notification)
        } catch (_: SecurityException) {
            // POST_NOTIFICATIONS not granted on Android 13+; Tier 2 still escalates
        }

        val record = stored ?: AlarmRecord(
            alarmId = alarmId,
            scheduleId = intent.getStringExtra(AlarmSchedulerHelper.EXTRA_SCHEDULE_ID) ?: "",
            week = intent.getIntExtra(AlarmSchedulerHelper.EXTRA_WEEK, 0),
            subjectName = subjectName,
            courseCode = intent.getStringExtra(AlarmSchedulerHelper.EXTRA_COURSE_CODE) ?: "",
            room = room,
            classTimeText = classTime,
            tier1AtMillis = System.currentTimeMillis(),
            tier2AtMillis = System.currentTimeMillis() + escalationMinutes * 60_000L,
            classStartMillis = intent.getLongExtra(
                AlarmSchedulerHelper.EXTRA_CLASS_START_MILLIS,
                System.currentTimeMillis() + 60 * 60_000L
            ),
            escalationDelayMinutes = escalationMinutes
        )

        val tier2At = System.currentTimeMillis() + escalationMinutes * 60_000L
        AlarmStore.markTier1Fired(context, alarmId, tier2At)
        AlarmSchedulerHelper.scheduleTier2(context, record, tier2At)
    }
}
