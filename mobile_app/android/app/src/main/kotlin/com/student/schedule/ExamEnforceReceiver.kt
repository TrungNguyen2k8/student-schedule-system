package com.student.schedule

import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat

class ExamEnforceReceiver : BroadcastReceiver() {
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
            ?: if (vi) "Môn thi sắp bắt đầu" else "Exam Starting"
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

        val dndActivated = ExamGuardScheduler.activateExamDnd(context, examEndMillis)

        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.cancel(ExamGuardScheduler.warnNotificationId(guardId))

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
            putExtra(ExamGuardScheduler.EXTRA_DND_ACTIVATED, dndActivated)
            putExtra(ExamGuardScheduler.EXTRA_AUTO_POWER_DIALOG, true)
        }
        val fullScreenPending = PendingIntent.getActivity(
            context,
            ExamGuardScheduler.enforceRequestCode(guardId),
            promptIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val title = if (vi) {
            "Bảo vệ phòng thi: $subjectName"
        } else {
            "Exam Room Protection: $subjectName"
        }
        val roomPrefix = if (room.isNotBlank()) {
            if (vi) "Phòng $room • " else "Room $room • "
        } else {
            ""
        }
        val body = if (vi) {
            if (dndActivated) {
                "${roomPrefix}Đã bật Im lặng tuyệt đối (DND). Hãy tắt nguồn điện thoại."
            } else {
                "${roomPrefix}Chạm để mở nhắc tắt nguồn điện thoại trước khi thi."
            }
        } else {
            if (dndActivated) {
                "${roomPrefix}Total Silence DND active. Please power off your phone."
            } else {
                "${roomPrefix}Tap to open the power-off prompt before your exam."
            }
        }

        val notification = NotificationCompat.Builder(
            context,
            ExamGuardScheduler.CHANNEL_EXAM_GUARD_ENFORCE_ID
        )
            .setSmallIcon(android.R.drawable.ic_lock_power_off)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setSilent(true)
            .setSound(null)
            .setVibrate(null)
            .setAutoCancel(true)
            .setFullScreenIntent(fullScreenPending, true)
            .setContentIntent(fullScreenPending)
            .build()

        try {
            NotificationManagerCompat.from(context)
                .notify(ExamGuardScheduler.enforceNotificationId(guardId), notification)
        } catch (_: SecurityException) {
            // POST_NOTIFICATIONS not granted on Android 13+
        }

        try {
            context.startActivity(promptIntent)
        } catch (_: Exception) {
            // FullScreenIntent notification handles lock-screen presentation on newer Android
        }
    }
}
