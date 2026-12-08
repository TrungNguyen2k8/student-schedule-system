package com.student.schedule

import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import androidx.core.app.NotificationCompat

class AlarmRingingService : Service() {

    companion object {
        const val ACTION_START_RINGING = "com.student.schedule.ACTION_START_RINGING"
        const val ACTION_DISMISS = "com.student.schedule.ACTION_DISMISS"
        const val ACTION_SNOOZE = "com.student.schedule.ACTION_SNOOZE"
        const val ACTION_CLOSE_ALARM_UI = "com.student.schedule.ACTION_CLOSE_ALARM_UI"
        private const val FOREGROUND_NOTIF_ID = 900001
        private const val SNOOZE_MINUTES = 5L
    }

    private var mediaPlayer: MediaPlayer? = null
    private var vibrator: Vibrator? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var currentAlarmId: Int = -1

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_DISMISS -> {
                val alarmId = intent.getIntExtra(AlarmSchedulerHelper.EXTRA_ALARM_ID, currentAlarmId)
                handleDismiss(alarmId)
                return START_NOT_STICKY
            }
            ACTION_SNOOZE -> {
                val alarmId = intent.getIntExtra(AlarmSchedulerHelper.EXTRA_ALARM_ID, currentAlarmId)
                handleSnooze(alarmId)
                return START_NOT_STICKY
            }
            ACTION_START_RINGING, null -> {
                val alarmId = intent?.getIntExtra(AlarmSchedulerHelper.EXTRA_ALARM_ID, -1) ?: -1
                currentAlarmId = alarmId
                val subjectName = intent?.getStringExtra(AlarmSchedulerHelper.EXTRA_SUBJECT_NAME)
                    ?: "Class Starting Soon"
                val room = intent?.getStringExtra(AlarmSchedulerHelper.EXTRA_ROOM) ?: ""
                val classTime = intent?.getStringExtra(AlarmSchedulerHelper.EXTRA_CLASS_TIME) ?: ""
                startAlarmForeground(alarmId, subjectName, room, classTime)
                return START_STICKY
            }
            else -> return START_NOT_STICKY
        }
    }

    private fun startAlarmForeground(
        alarmId: Int,
        subjectName: String,
        room: String,
        classTime: String
    ) {
        AlarmSchedulerHelper.ensureNotificationChannels(this)
        acquireWakeLock()

        val fullScreenIntent = Intent(this, FullScreenAlarmActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra(AlarmSchedulerHelper.EXTRA_ALARM_ID, alarmId)
            putExtra(AlarmSchedulerHelper.EXTRA_SUBJECT_NAME, subjectName)
            putExtra(AlarmSchedulerHelper.EXTRA_ROOM, room)
            putExtra(AlarmSchedulerHelper.EXTRA_CLASS_TIME, classTime)
        }
        val fullScreenPending = PendingIntent.getActivity(
            this,
            900100,
            fullScreenIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val dismissIntent = Intent(this, AlarmRingingService::class.java).apply {
            action = ACTION_DISMISS
            putExtra(AlarmSchedulerHelper.EXTRA_ALARM_ID, alarmId)
        }
        val dismissPending = PendingIntent.getService(
            this,
            900101,
            dismissIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val snoozeIntent = Intent(this, AlarmRingingService::class.java).apply {
            action = ACTION_SNOOZE
            putExtra(AlarmSchedulerHelper.EXTRA_ALARM_ID, alarmId)
        }
        val snoozePending = PendingIntent.getService(
            this,
            900102,
            snoozeIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val contentLine = buildString {
            if (room.isNotBlank()) append("Room $room")
            if (room.isNotBlank() && classTime.isNotBlank()) append(" • ")
            if (classTime.isNotBlank()) append(classTime)
            if (isEmpty()) append("Tap to open alarm")
        }

        val notification = NotificationCompat.Builder(this, AlarmSchedulerHelper.CHANNEL_TIER2_ID)
            .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle("ALARM: $subjectName")
            .setContentText(contentLine)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setAutoCancel(false)
            .setFullScreenIntent(fullScreenPending, true)
            .setContentIntent(fullScreenPending)
            .addAction(android.R.drawable.ic_menu_close_clear_cancel, "Dismiss", dismissPending)
            .addAction(android.R.drawable.ic_popup_sync, "Snooze 5m", snoozePending)
            .build()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                FOREGROUND_NOTIF_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
            )
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                FOREGROUND_NOTIF_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
            )
        } else {
            startForeground(FOREGROUND_NOTIF_ID, notification)
        }

        startAlarmSound()
        startVibration()

        try {
            startActivity(fullScreenIntent)
        } catch (_: Exception) {
            // FullScreenIntent notification handles lock-screen presentation on newer Android
        }
    }

    private fun startAlarmSound() {
        stopAlarmSound()
        val alarmUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
            ?: return

        try {
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ALARM)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()

            mediaPlayer = MediaPlayer().apply {
                setAudioAttributes(attrs)
                setDataSource(this@AlarmRingingService, alarmUri)
                isLooping = true
                prepare()
                start()
            }
        } catch (_: Exception) {
            stopAlarmSound()
        }
    }

    private fun stopAlarmSound() {
        try {
            mediaPlayer?.let { mp ->
                if (mp.isPlaying) {
                    mp.stop()
                }
                mp.reset()
                mp.release()
            }
        } catch (_: Exception) {
        } finally {
            mediaPlayer = null
        }
    }

    private fun startVibration() {
        stopVibration()
        val vib = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val manager = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager
            manager.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
        }
        vibrator = vib
        if (!vib.hasVibrator()) return

        val pattern = longArrayOf(0, 600, 400)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ALARM)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            @Suppress("DEPRECATION")
            vib.vibrate(VibrationEffect.createWaveform(pattern, 0), attrs)
        } else {
            @Suppress("DEPRECATION")
            vib.vibrate(pattern, 0)
        }
    }

    private fun stopVibration() {
        try {
            vibrator?.cancel()
        } catch (_: Exception) {
        } finally {
            vibrator = null
        }
    }

    private fun handleDismiss(alarmId: Int) {
        if (alarmId > 0) {
            AlarmStore.markAcknowledged(this, alarmId)
            AlarmSchedulerHelper.cancelTier2(this, alarmId)
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.cancel(AlarmSchedulerHelper.tier1NotificationId(alarmId))
        }
        stopRingingAndCloseUi()
    }

    private fun handleSnooze(alarmId: Int) {
        if (alarmId > 0) {
            val snoozeAt = System.currentTimeMillis() + SNOOZE_MINUTES * 60_000L
            val stored = AlarmStore.get(this, alarmId)
            if (stored != null) {
                AlarmStore.updateTier2Time(this, alarmId, snoozeAt)
                AlarmSchedulerHelper.scheduleTier2(this, stored, snoozeAt)
            }
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.cancel(AlarmSchedulerHelper.tier1NotificationId(alarmId))
        }
        stopRingingAndCloseUi()
    }

    private fun stopRingingAndCloseUi() {
        stopAlarmSound()
        stopVibration()
        releaseWakeLock()

        sendBroadcast(Intent(ACTION_CLOSE_ALARM_UI).apply {
            setPackage(packageName)
        })

        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun acquireWakeLock() {
        if (wakeLock?.isHeld == true) return
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = pm.newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK,
            "StudentSchedule::AlarmRingingWakeLock"
        ).apply {
            acquire(10 * 60 * 1000L)
        }
    }

    private fun releaseWakeLock() {
        try {
            wakeLock?.let {
                if (it.isHeld) it.release()
            }
        } catch (_: Exception) {
        } finally {
            wakeLock = null
        }
    }

    override fun onDestroy() {
        stopAlarmSound()
        stopVibration()
        releaseWakeLock()
        super.onDestroy()
    }
}
