package com.student.schedule

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import java.util.Locale

object ExamGuardScheduler {

    const val CHANNEL_EXAM_GUARD_WARN_ID = "exam_room_warning"
    const val CHANNEL_EXAM_GUARD_ENFORCE_ID = "exam_room_protection_silent"

    const val EXTRA_GUARD_ID = "extra_guard_id"
    const val EXTRA_SCHEDULE_ID = "extra_schedule_id"
    const val EXTRA_WEEK = "extra_week"
    const val EXTRA_SUBJECT_NAME = "extra_subject_name"
    const val EXTRA_COURSE_CODE = "extra_course_code"
    const val EXTRA_ROOM = "extra_room"
    const val EXTRA_EXAM_TIME = "extra_exam_time"
    const val EXTRA_WARN_AT_MILLIS = "extra_warn_at_millis"
    const val EXTRA_ENFORCE_AT_MILLIS = "extra_enforce_at_millis"
    const val EXTRA_EXAM_START_MILLIS = "extra_exam_start_millis"
    const val EXTRA_EXAM_END_MILLIS = "extra_exam_end_millis"
    const val EXTRA_DND_ACTIVATED = "extra_dnd_activated"
    const val EXTRA_AUTO_POWER_DIALOG = "extra_auto_power_dialog"

    const val RESTORE_DND_REQ_CODE = 900_000_001
    const val RESTORE_DND_NOTIF_ID = 900_000_002
    private const val SHOW_INTENT_REQ_CODE = 500_000_000

    private fun baseCode(guardId: Int): Int =
        500_000_000 + ((guardId and 0x7FFFFFFF) % 40_000_000) * 10

    fun warnRequestCode(guardId: Int): Int = baseCode(guardId) + 1
    fun enforceRequestCode(guardId: Int): Int = baseCode(guardId) + 2
    fun dismissRequestCode(guardId: Int): Int = baseCode(guardId) + 3
    fun powerMenuRequestCode(guardId: Int): Int = baseCode(guardId) + 4
    fun warnNotificationId(guardId: Int): Int = baseCode(guardId) + 1
    fun enforceNotificationId(guardId: Int): Int = baseCode(guardId) + 2

    fun isVietnamese(): Boolean =
        Locale.getDefault().language.equals("vi", ignoreCase = true)

    fun ensureNotificationChannels(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val vi = isVietnamese()

        if (nm.getNotificationChannel(CHANNEL_EXAM_GUARD_WARN_ID) == null) {
            val warnChannel = NotificationChannel(
                CHANNEL_EXAM_GUARD_WARN_ID,
                if (vi) "Cảnh báo phòng thi (2 phút)" else "Exam Room Warning (2 min)",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = if (vi) {
                    "Nhắc tắt nguồn điện thoại 2 phút trước giờ thi"
                } else {
                    "Reminds you to power off your phone 2 minutes before an exam"
                }
                enableVibration(true)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
            nm.createNotificationChannel(warnChannel)
        }

        if (nm.getNotificationChannel(CHANNEL_EXAM_GUARD_ENFORCE_ID) == null) {
            val enforceChannel = NotificationChannel(
                CHANNEL_EXAM_GUARD_ENFORCE_ID,
                if (vi) "Bảo vệ phòng thi (Im lặng)" else "Exam Room Protection (Silent)",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = if (vi) {
                    "Bật im lặng tuyệt đối và mở nhắc tắt nguồn trước khi vào phòng thi"
                } else {
                    "Enforces Total Silence DND and displays silent power-off prompt before an exam"
                }
                setSound(null, null)
                enableVibration(false)
                setBypassDnd(true)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
            nm.createNotificationChannel(enforceChannel)
        }
    }

    fun scheduleExamGuard(context: Context, record: ExamGuardRecord) {
        ensureNotificationChannels(context)
        ExamGuardStore.save(context, record)
        if (record.dismissed) return

        val now = System.currentTimeMillis()
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        scheduleExamGuardAlarmsOnly(context, alarmManager, record, now)
    }

    fun replaceAllExamGuards(context: Context, records: List<ExamGuardRecord>) {
        ensureNotificationChannels(context)
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val existing = ExamGuardStore.getAll(context)
        existing.forEach { cancelExamGuardIntentsOnly(context, alarmManager, nm, it.guardId) }
        ExamGuardStore.replaceAll(context, records)
        val now = System.currentTimeMillis()
        records.forEach { record ->
            if (!record.dismissed) {
                scheduleExamGuardAlarmsOnly(context, alarmManager, record, now)
            }
        }
    }

    private fun scheduleExamGuardAlarmsOnly(
        context: Context,
        alarmManager: AlarmManager,
        record: ExamGuardRecord,
        now: Long
    ) {
        if (record.warnAtMillis > now) {
            val warnIntent = Intent(context, ExamWarningReceiver::class.java).apply {
                putExtrasFromRecord(this, record)
            }
            val warnPending = PendingIntent.getBroadcast(
                context,
                warnRequestCode(record.guardId),
                warnIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            scheduleAlarmClock(context, alarmManager, record.warnAtMillis, warnPending)
        }

        if (record.enforceAtMillis > now) {
            val enforceIntent = Intent(context, ExamEnforceReceiver::class.java).apply {
                putExtrasFromRecord(this, record)
            }
            val enforcePending = PendingIntent.getBroadcast(
                context,
                enforceRequestCode(record.guardId),
                enforceIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            scheduleAlarmClock(context, alarmManager, record.enforceAtMillis, enforcePending)
        }
    }

    private fun cancelExamGuardIntentsOnly(
        context: Context,
        alarmManager: AlarmManager,
        nm: NotificationManager,
        guardId: Int
    ) {
        val warnIntent = Intent(context, ExamWarningReceiver::class.java)
        val warnPending = PendingIntent.getBroadcast(
            context,
            warnRequestCode(guardId),
            warnIntent,
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
        )
        if (warnPending != null) {
            alarmManager.cancel(warnPending)
            warnPending.cancel()
        }

        val enforceIntent = Intent(context, ExamEnforceReceiver::class.java)
        val enforcePending = PendingIntent.getBroadcast(
            context,
            enforceRequestCode(guardId),
            enforceIntent,
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
        )
        if (enforcePending != null) {
            alarmManager.cancel(enforcePending)
            enforcePending.cancel()
        }

        nm.cancel(warnNotificationId(guardId))
        nm.cancel(enforceNotificationId(guardId))
    }

    fun cancelExamGuard(context: Context, guardId: Int) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        cancelExamGuardIntentsOnly(context, alarmManager, nm, guardId)
        ExamGuardStore.remove(context, guardId)
    }

    fun cancelEnforceAlarm(context: Context, guardId: Int) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val enforceIntent = Intent(context, ExamEnforceReceiver::class.java)
        val enforcePending = PendingIntent.getBroadcast(
            context,
            enforceRequestCode(guardId),
            enforceIntent,
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
        )
        if (enforcePending != null) {
            alarmManager.cancel(enforcePending)
            enforcePending.cancel()
        }
    }

    fun cancelAllExamGuards(context: Context) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val records = ExamGuardStore.getAll(context)
        records.forEach { cancelExamGuardIntentsOnly(context, alarmManager, nm, it.guardId) }
        ExamGuardStore.clearAll(context)
    }

    fun isDndAccessGranted(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        return nm.isNotificationPolicyAccessGranted
    }

    fun activateExamDnd(context: Context, examEndMillis: Long): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return false
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (!nm.isNotificationPolicyAccessGranted) {
            return false
        }

        val currentFilter = nm.currentInterruptionFilter
        val wasActive = ExamGuardStore.getDndState(context).dndActive
        val state = ExamGuardStore.recordDndActivated(context, currentFilter, examEndMillis)

        return try {
            nm.setInterruptionFilter(NotificationManager.INTERRUPTION_FILTER_NONE)
            scheduleRestoreDnd(context, state.restoreAtMillis)
            true
        } catch (_: SecurityException) {
            if (!wasActive) {
                ExamGuardStore.clearDndState(context)
            }
            false
        }
    }

    fun scheduleRestoreDnd(context: Context, restoreAtMillis: Long) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val intent = Intent(context, ExamRestoreDndReceiver::class.java)
        val pendingIntent = PendingIntent.getBroadcast(
            context,
            RESTORE_DND_REQ_CODE,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val safeTrigger = maxOf(restoreAtMillis, System.currentTimeMillis() + 1_000L)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                if (alarmManager.canScheduleExactAlarms()) {
                    alarmManager.setExactAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP,
                        safeTrigger,
                        pendingIntent
                    )
                } else {
                    alarmManager.setAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP,
                        safeTrigger,
                        pendingIntent
                    )
                }
            } else {
                alarmManager.setExactAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    safeTrigger,
                    pendingIntent
                )
            }
        } catch (_: SecurityException) {
            alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, safeTrigger, pendingIntent)
        }
    }

    fun cancelRestoreDndAlarm(context: Context) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val intent = Intent(context, ExamRestoreDndReceiver::class.java)
        val pending = PendingIntent.getBroadcast(
            context,
            RESTORE_DND_REQ_CODE,
            intent,
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
        )
        if (pending != null) {
            alarmManager.cancel(pending)
            pending.cancel()
        }
    }

    fun restoreExamDndIfNeeded(context: Context, force: Boolean = false): Boolean {
        val state = ExamGuardStore.getDndState(context)
        if (!state.dndActive) return false

        val now = System.currentTimeMillis()
        if (!force && now < state.restoreAtMillis - 5_000L) {
            return false
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (!nm.isNotificationPolicyAccessGranted) {
                ExamGuardStore.clearDndState(context)
                cancelRestoreDndAlarm(context)
                return false
            }
            val targetFilter = if (state.previousInterruptionFilter > 0) {
                state.previousInterruptionFilter
            } else {
                NotificationManager.INTERRUPTION_FILTER_ALL
            }
            try {
                nm.setInterruptionFilter(targetFilter)
            } catch (_: SecurityException) {
                return false
            }
        }

        ExamGuardStore.clearDndState(context)
        cancelRestoreDndAlarm(context)
        return true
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
            SHOW_INTENT_REQ_CODE,
            showIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val safeTrigger = maxOf(triggerAtMillis, System.currentTimeMillis() + 500L)
        val clockInfo = AlarmManager.AlarmClockInfo(safeTrigger, showPending)
        try {
            alarmManager.setAlarmClock(clockInfo, operation)
        } catch (_: SecurityException) {
            alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, safeTrigger, operation)
        }
    }

    fun putExtrasFromRecord(intent: Intent, record: ExamGuardRecord) {
        intent.putExtra(EXTRA_GUARD_ID, record.guardId)
        intent.putExtra(EXTRA_SCHEDULE_ID, record.scheduleId)
        intent.putExtra(EXTRA_WEEK, record.week)
        intent.putExtra(EXTRA_SUBJECT_NAME, record.subjectName)
        intent.putExtra(EXTRA_COURSE_CODE, record.courseCode)
        intent.putExtra(EXTRA_ROOM, record.room)
        intent.putExtra(EXTRA_EXAM_TIME, record.examTimeText)
        intent.putExtra(EXTRA_WARN_AT_MILLIS, record.warnAtMillis)
        intent.putExtra(EXTRA_ENFORCE_AT_MILLIS, record.enforceAtMillis)
        intent.putExtra(EXTRA_EXAM_START_MILLIS, record.examStartMillis)
        intent.putExtra(EXTRA_EXAM_END_MILLIS, record.examEndMillis)
    }
}
