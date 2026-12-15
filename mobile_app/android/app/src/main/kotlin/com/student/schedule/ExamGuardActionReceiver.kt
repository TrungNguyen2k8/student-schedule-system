package com.student.schedule

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class ExamGuardActionReceiver : BroadcastReceiver() {

    companion object {
        const val ACTION_DISMISS_GUARD = "com.student.schedule.ACTION_DISMISS_GUARD"
        const val ACTION_OPEN_POWER_MENU = "com.student.schedule.ACTION_OPEN_POWER_MENU"
    }

    override fun onReceive(context: Context, intent: Intent) {
        val guardId = intent.getIntExtra(ExamGuardScheduler.EXTRA_GUARD_ID, -1)

        when (intent.action) {
            ACTION_DISMISS_GUARD -> {
                if (guardId <= 0) return
                ExamGuardStore.markDismissed(context, guardId)
                ExamGuardScheduler.cancelEnforceAlarm(context, guardId)
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                nm.cancel(ExamGuardScheduler.warnNotificationId(guardId))
                nm.cancel(ExamGuardScheduler.enforceNotificationId(guardId))
            }

            ACTION_OPEN_POWER_MENU -> {
                val opened = ExamPowerAccessibilityService.requestPowerDialog()
                if (!opened) {
                    val stored = if (guardId > 0) ExamGuardStore.get(context, guardId) else null
                    val dndActive = ExamGuardStore.getDndState(context).dndActive
                    val promptIntent = Intent(context, ExamPowerPromptActivity::class.java).apply {
                        flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                            Intent.FLAG_ACTIVITY_CLEAR_TOP or
                            Intent.FLAG_ACTIVITY_SINGLE_TOP
                        putExtra(ExamGuardScheduler.EXTRA_GUARD_ID, guardId)
                        putExtra(
                            ExamGuardScheduler.EXTRA_SUBJECT_NAME,
                            intent.getStringExtra(ExamGuardScheduler.EXTRA_SUBJECT_NAME)
                                ?: stored?.subjectName ?: ""
                        )
                        putExtra(
                            ExamGuardScheduler.EXTRA_COURSE_CODE,
                            intent.getStringExtra(ExamGuardScheduler.EXTRA_COURSE_CODE)
                                ?: stored?.courseCode ?: ""
                        )
                        putExtra(
                            ExamGuardScheduler.EXTRA_ROOM,
                            intent.getStringExtra(ExamGuardScheduler.EXTRA_ROOM)
                                ?: stored?.room ?: ""
                        )
                        putExtra(
                            ExamGuardScheduler.EXTRA_EXAM_TIME,
                            intent.getStringExtra(ExamGuardScheduler.EXTRA_EXAM_TIME)
                                ?: stored?.examTimeText ?: ""
                        )
                        putExtra(
                            ExamGuardScheduler.EXTRA_EXAM_END_MILLIS,
                            intent.getLongExtra(
                                ExamGuardScheduler.EXTRA_EXAM_END_MILLIS,
                                stored?.examEndMillis ?: 0L
                            )
                        )
                        putExtra(ExamGuardScheduler.EXTRA_DND_ACTIVATED, dndActive)
                        putExtra(ExamGuardScheduler.EXTRA_AUTO_POWER_DIALOG, false)
                    }
                    try {
                        context.startActivity(promptIntent)
                    } catch (_: Exception) {
                    }
                }
            }
        }
    }
}
