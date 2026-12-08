package com.student.schedule

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.core.content.ContextCompat

class Tier2AlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val alarmId = intent.getIntExtra(AlarmSchedulerHelper.EXTRA_ALARM_ID, -1)
        if (alarmId <= 0) return

        val stored = AlarmStore.get(context, alarmId)
        if (stored != null && stored.acknowledged) {
            return
        }

        val serviceIntent = Intent(context, AlarmRingingService::class.java).apply {
            action = AlarmRingingService.ACTION_START_RINGING
            putExtra(AlarmSchedulerHelper.EXTRA_ALARM_ID, alarmId)
            putExtra(
                AlarmSchedulerHelper.EXTRA_SUBJECT_NAME,
                intent.getStringExtra(AlarmSchedulerHelper.EXTRA_SUBJECT_NAME)
                    ?: stored?.subjectName ?: "Class Starting Soon"
            )
            putExtra(
                AlarmSchedulerHelper.EXTRA_ROOM,
                intent.getStringExtra(AlarmSchedulerHelper.EXTRA_ROOM)
                    ?: stored?.room ?: ""
            )
            putExtra(
                AlarmSchedulerHelper.EXTRA_CLASS_TIME,
                intent.getStringExtra(AlarmSchedulerHelper.EXTRA_CLASS_TIME)
                    ?: stored?.classTimeText ?: ""
            )
        }
        ContextCompat.startForegroundService(context, serviceIntent)
    }
}
