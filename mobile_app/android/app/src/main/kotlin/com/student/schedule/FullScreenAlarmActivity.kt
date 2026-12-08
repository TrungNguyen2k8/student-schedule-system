package com.student.schedule

import android.app.Activity
import android.app.KeyguardManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import android.widget.Button
import android.widget.TextView
import androidx.core.content.ContextCompat

class FullScreenAlarmActivity : Activity() {

    private var alarmId: Int = -1

    private val closeReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            finishAndRemoveTaskSafely()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        configureLockScreenWindow()
        setContentView(R.layout.activity_full_screen_alarm)

        ContextCompat.registerReceiver(
            this,
            closeReceiver,
            IntentFilter(AlarmRingingService.ACTION_CLOSE_ALARM_UI),
            ContextCompat.RECEIVER_NOT_EXPORTED
        )

        bindIntent(intent)

        findViewById<Button>(R.id.btnDismiss).setOnClickListener {
            val dismissIntent = Intent(this, AlarmRingingService::class.java).apply {
                action = AlarmRingingService.ACTION_DISMISS
                putExtra(AlarmSchedulerHelper.EXTRA_ALARM_ID, alarmId)
            }
            startService(dismissIntent)
            finishAndRemoveTaskSafely()
        }

        findViewById<Button>(R.id.btnSnooze).setOnClickListener {
            val snoozeIntent = Intent(this, AlarmRingingService::class.java).apply {
                action = AlarmRingingService.ACTION_SNOOZE
                putExtra(AlarmSchedulerHelper.EXTRA_ALARM_ID, alarmId)
            }
            startService(snoozeIntent)
            finishAndRemoveTaskSafely()
        }
    }

    override fun onNewIntent(intent: Intent?) {
        super.onNewIntent(intent)
        if (intent != null) {
            setIntent(intent)
            bindIntent(intent)
        }
    }

    private fun bindIntent(intent: Intent) {
        alarmId = intent.getIntExtra(AlarmSchedulerHelper.EXTRA_ALARM_ID, -1)
        val subjectName = intent.getStringExtra(AlarmSchedulerHelper.EXTRA_SUBJECT_NAME)
            ?: "Class Reminder"
        val room = intent.getStringExtra(AlarmSchedulerHelper.EXTRA_ROOM) ?: ""
        val classTime = intent.getStringExtra(AlarmSchedulerHelper.EXTRA_CLASS_TIME) ?: ""

        findViewById<TextView>(R.id.tvSubjectName).text = subjectName
        findViewById<TextView>(R.id.tvRoom).text =
            if (room.isNotBlank()) "Room: $room" else "Room TBA"
        findViewById<TextView>(R.id.tvAlarmTime).text =
            if (classTime.isNotBlank()) classTime else "Starting Soon"
    }

    private fun configureLockScreenWindow() {
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
            val km = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
            km.requestDismissKeyguard(this, null)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or
                    WindowManager.LayoutParams.FLAG_DISMISS_KEYGUARD
            )
        }
    }

    private fun finishAndRemoveTaskSafely() {
        if (!isFinishing) {
            finishAndRemoveTask()
        }
    }

    override fun onDestroy() {
        try {
            unregisterReceiver(closeReceiver)
        } catch (_: IllegalArgumentException) {
        }
        super.onDestroy()
    }
}
