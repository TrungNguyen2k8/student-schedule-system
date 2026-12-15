package com.student.schedule

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat

class ExamWarningReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val guardId = intent.getIntExtra(ExamGuardScheduler.EXTRA_GUARD_ID, -1)
        if (guardId <= 0) return

        val stored = ExamGuardStore.get(context, guardId)
        if (stored != null && stored.dismissed) {
            return
        }

        val vi = ExamGuardScheduler.isVietnamese()
        val subjectName = intent.getStringExtra(ExamGuardScheduler.EXTRA_SUBJECT_NAME)
            ?: stored?.subjectName
            ?: if (vi) "Môn thi sắp bắt đầu" else "Upcoming Exam"
        val courseCode = intent.getStringExtra(ExamGuardScheduler.EXTRA_COURSE_CODE)
            ?: stored?.courseCode ?: ""
        val room = intent.getStringExtra(ExamGuardScheduler.EXTRA_ROOM)
            ?: stored?.room ?: ""
        val examTime = intent.getStringExtra(ExamGuardScheduler.EXTRA_EXAM_TIME)
            ?: stored?.examTimeText ?: ""
        val examEndMillis = intent.getLongExtra(
            ExamGuardScheduler.EXTRA_EXAM_END_MILLIS,
            stored?.examEndMillis ?: (System.currentTimeMillis() + 90 * 60_000L)
        )

        ExamGuardScheduler.ensureNotificationChannels(context)

        val powerMenuIntent = Intent(context, ExamGuardActionReceiver::class.java).apply {
            action = ExamGuardActionReceiver.ACTION_OPEN_POWER_MENU
            putExtra(ExamGuardScheduler.EXTRA_GUARD_ID, guardId)
            putExtra(ExamGuardScheduler.EXTRA_SUBJECT_NAME, subjectName)
            putExtra(ExamGuardScheduler.EXTRA_COURSE_CODE, courseCode)
            putExtra(ExamGuardScheduler.EXTRA_ROOM, room)
            putExtra(ExamGuardScheduler.EXTRA_EXAM_TIME, examTime)
            putExtra(ExamGuardScheduler.EXTRA_EXAM_END_MILLIS, examEndMillis)
        }
        val powerMenuPending = PendingIntent.getBroadcast(
            context,
            ExamGuardScheduler.powerMenuRequestCode(guardId),
            powerMenuIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val dismissIntent = Intent(context, ExamGuardActionReceiver::class.java).apply {
            action = ExamGuardActionReceiver.ACTION_DISMISS_GUARD
            putExtra(ExamGuardScheduler.EXTRA_GUARD_ID, guardId)
        }
        val dismissPending = PendingIntent.getBroadcast(
            context,
            ExamGuardScheduler.dismissRequestCode(guardId),
            dismissIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val promptIntent = Intent(context, ExamPowerPromptActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra(ExamGuardScheduler.EXTRA_GUARD_ID, guardId)
            putExtra(ExamGuardScheduler.EXTRA_SUBJECT_NAME, subjectName)
            putExtra(ExamGuardScheduler.EXTRA_COURSE_CODE, courseCode)
            putExtra(ExamGuardScheduler.EXTRA_ROOM, room)
            putExtra(ExamGuardScheduler.EXTRA_EXAM_TIME, examTime)
            putExtra(ExamGuardScheduler.EXTRA_EXAM_END_MILLIS, examEndMillis)
            putExtra(ExamGuardScheduler.EXTRA_DND_ACTIVATED, false)
            putExtra(ExamGuardScheduler.EXTRA_AUTO_POWER_DIALOG, false)
        }
        val promptPending = PendingIntent.getActivity(
            context,
            ExamGuardScheduler.warnRequestCode(guardId),
            promptIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val roomLabel = if (room.isNotBlank()) {
            if (vi) "Phòng $room • " else "Room $room • "
        } else {
            ""
        }
        val timeLabel = if (examTime.isNotBlank()) "$examTime — " else ""
        val title = if (vi) {
            "Sắp thi (2 phút nữa): $subjectName"
        } else {
            "Exam in 2 min: $subjectName"
        }
        val body = if (vi) {
            "${roomLabel}${timeLabel}Vui lòng tắt nguồn điện thoại trước khi vào phòng thi."
        } else {
            "${roomLabel}${timeLabel}Please power off your phone before entering the exam room."
        }
        val powerActionLabel = if (vi) "Mở Menu Nguồn" else "Power Menu"
        val dismissActionLabel = if (vi) "Bỏ qua" else "Dismiss"

        val notification = NotificationCompat.Builder(
            context,
            ExamGuardScheduler.CHANNEL_EXAM_GUARD_WARN_ID
        )
            .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setContentIntent(promptPending)
            .addAction(
                android.R.drawable.ic_lock_power_off,
                powerActionLabel,
                powerMenuPending
            )
            .addAction(
                android.R.drawable.ic_menu_close_clear_cancel,
                dismissActionLabel,
                dismissPending
            )
            .setAutoCancel(true)
            .build()

        try {
            NotificationManagerCompat.from(context)
                .notify(ExamGuardScheduler.warnNotificationId(guardId), notification)
        } catch (_: SecurityException) {
            // POST_NOTIFICATIONS not granted on Android 13+; T-1m enforcement still proceeds
        }
    }
}
