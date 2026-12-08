package com.student.schedule

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class AcknowledgeReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val alarmId = intent.getIntExtra(AlarmSchedulerHelper.EXTRA_ALARM_ID, -1)
        if (alarmId <= 0) return

        AlarmSchedulerHelper.cancelTier2(context, alarmId)
        AlarmStore.markAcknowledged(context, alarmId)

        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.cancel(AlarmSchedulerHelper.tier1NotificationId(alarmId))
    }
}
