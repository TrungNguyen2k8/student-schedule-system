package com.student.schedule

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat

class ExamRestoreDndReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val now = System.currentTimeMillis()
        val restored = ExamGuardScheduler.restoreExamDndIfNeeded(context, force = false)
        ExamGuardStore.removeExpired(context, now)

        if (!restored) return

        ExamGuardScheduler.ensureNotificationChannels(context)
        val vi = ExamGuardScheduler.isVietnamese()
        val title = if (vi) {
            "Đã khôi phục âm thanh sau giờ thi"
        } else {
            "Sound restored after exam"
        }
        val body = if (vi) {
            "Chế độ Không làm phiền đã tự động tắt."
        } else {
            "Total Silence Do Not Disturb has been turned off."
        }

        val notification = NotificationCompat.Builder(
            context,
            ExamGuardScheduler.CHANNEL_EXAM_GUARD_ENFORCE_ID
        )
            .setSmallIcon(android.R.drawable.ic_lock_silent_mode_off)
            .setContentTitle(title)
            .setContentText(body)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setSilent(true)
            .setSound(null)
            .setVibrate(null)
            .setAutoCancel(true)
            .build()

        try {
            NotificationManagerCompat.from(context)
                .notify(ExamGuardScheduler.RESTORE_DND_NOTIF_ID, notification)
        } catch (_: SecurityException) {
            // POST_NOTIFICATIONS not granted
        }
    }
}
