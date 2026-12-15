package com.student.schedule

import android.app.Activity
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.View
import android.view.WindowManager
import android.widget.Button
import android.widget.TextView

class ExamPowerPromptActivity : Activity() {

    private val mainHandler = Handler(Looper.getMainLooper())
    private var autoPowerRunnable: Runnable? = null
    private var autoPowerTriggered = false
    private var guardId: Int = -1
    private var dndActivated: Boolean = false

    private lateinit var tvExamBadge: TextView
    private lateinit var tvExamTime: TextView
    private lateinit var tvExamSubject: TextView
    private lateinit var tvExamRoom: TextView
    private lateinit var tvDndStatusBanner: TextView
    private lateinit var tvPowerFallbackHint: TextView
    private lateinit var btnOpenPowerMenu: Button
    private lateinit var btnOpenAccessibilitySettings: Button
    private lateinit var btnKeepSilentClose: Button
    private lateinit var btnRestoreSound: Button

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        configureLockScreenWindow()
        setContentView(R.layout.activity_exam_power_prompt)

        tvExamBadge = findViewById(R.id.tvExamBadge)
        tvExamTime = findViewById(R.id.tvExamTime)
        tvExamSubject = findViewById(R.id.tvExamSubject)
        tvExamRoom = findViewById(R.id.tvExamRoom)
        tvDndStatusBanner = findViewById(R.id.tvDndStatusBanner)
        tvPowerFallbackHint = findViewById(R.id.tvPowerFallbackHint)
        btnOpenPowerMenu = findViewById(R.id.btnOpenPowerMenu)
        btnOpenAccessibilitySettings = findViewById(R.id.btnOpenAccessibilitySettings)
        btnKeepSilentClose = findViewById(R.id.btnKeepSilentClose)
        btnRestoreSound = findViewById(R.id.btnRestoreSound)

        bindIntent(intent)

        btnOpenPowerMenu.setOnClickListener {
            val opened = ExamPowerAccessibilityService.requestPowerDialog()
            if (!opened) {
                showPowerMenuUnavailableHint()
            } else {
                hidePowerMenuUnavailableHint()
            }
        }

        btnOpenAccessibilitySettings.setOnClickListener {
            try {
                startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
            } catch (_: Exception) {
            }
        }

        btnKeepSilentClose.setOnClickListener {
            clearGuardNotifications()
            finishAndRemoveTaskSafely()
        }

        btnRestoreSound.setOnClickListener {
            ExamGuardScheduler.restoreExamDndIfNeeded(this, force = true)
            clearGuardNotifications()
            finishAndRemoveTaskSafely()
        }

        scheduleAutoPowerDialogIfNeeded(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        autoPowerTriggered = false
        bindIntent(intent)
        scheduleAutoPowerDialogIfNeeded(intent)
    }

    override fun onResume() {
        super.onResume()
        if (ExamPowerAccessibilityService.isEnabled(this)) {
            hidePowerMenuUnavailableHint()
        }
    }

    private fun bindIntent(intent: Intent) {
        val vi = ExamGuardScheduler.isVietnamese()
        guardId = intent.getIntExtra(ExamGuardScheduler.EXTRA_GUARD_ID, -1)
        val stored = if (guardId > 0) ExamGuardStore.get(this, guardId) else null

        val subjectName = intent.getStringExtra(ExamGuardScheduler.EXTRA_SUBJECT_NAME)
            ?.takeIf { it.isNotBlank() }
            ?: stored?.subjectName
            ?: if (vi) "Môn thi" else "Exam"
        val courseCode = intent.getStringExtra(ExamGuardScheduler.EXTRA_COURSE_CODE)
            ?.takeIf { it.isNotBlank() }
            ?: stored?.courseCode ?: ""
        val room = intent.getStringExtra(ExamGuardScheduler.EXTRA_ROOM)
            ?.takeIf { it.isNotBlank() }
            ?: stored?.room ?: ""
        val examTime = intent.getStringExtra(ExamGuardScheduler.EXTRA_EXAM_TIME)
            ?.takeIf { it.isNotBlank() }
            ?: stored?.examTimeText ?: ""

        val dndStateActive = ExamGuardStore.getDndState(this).dndActive
        dndActivated = intent.getBooleanExtra(ExamGuardScheduler.EXTRA_DND_ACTIVATED, false) ||
            dndStateActive

        tvExamBadge.text = if (vi) "BẢO VỆ PHÒNG THI" else "EXAM ROOM PROTECTION"
        tvExamTime.text = if (examTime.isNotBlank()) {
            examTime
        } else if (vi) {
            "Sắp vào giờ thi"
        } else {
            "Exam Starting Soon"
        }
        tvExamSubject.text = if (courseCode.isNotBlank()) {
            "$subjectName ($courseCode)"
        } else {
            subjectName
        }
        tvExamRoom.text = when {
            room.isNotBlank() && vi -> "Phòng thi: $room"
            room.isNotBlank() -> "Room: $room"
            vi -> "Vui lòng kiểm tra phòng thi"
            else -> "Room TBA"
        }

        if (dndActivated) {
            tvDndStatusBanner.setBackgroundColor(Color.parseColor("#FF065F46"))
            tvDndStatusBanner.setTextColor(Color.parseColor("#FFD1FAE5"))
            tvDndStatusBanner.text = if (vi) {
                "Im lặng tuyệt đối (DND) ĐANG BẬT — Hãy tắt nguồn điện thoại trước khi vào phòng thi."
            } else {
                "Total Silence DND is ACTIVE — Please power off your phone before entering the exam room."
            }
            btnRestoreSound.visibility = View.VISIBLE
        } else {
            tvDndStatusBanner.setBackgroundColor(Color.parseColor("#FF78350F"))
            tvDndStatusBanner.setTextColor(Color.parseColor("#FFFEF3C7"))
            tvDndStatusBanner.text = if (vi) {
                "Chế độ Im lặng tuyệt đối chưa bật — Hãy tắt nguồn hoặc bật Im lặng thủ công."
            } else {
                "Total Silence DND is NOT active — Please power off or mute your phone manually."
            }
            btnRestoreSound.visibility = View.GONE
        }

        btnOpenPowerMenu.text = if (vi) "Mở Menu Tắt Nguồn" else "Open Power Menu"
        btnOpenAccessibilitySettings.text = if (vi) {
            "Bật Trợ năng Mở Menu Nguồn"
        } else {
            "Enable Power Menu Accessibility"
        }
        btnKeepSilentClose.text = if (vi) "Giữ Im Lặng & Đóng" else "Keep Silent & Close"
        btnRestoreSound.text = if (vi) "Tắt Im Lặng Ngay" else "Restore Sound Now"
        tvPowerFallbackHint.text = if (vi) {
            "Dịch vụ Trợ năng chưa bật. Nhấn giữ nút Nguồn vật lý để tắt máy, hoặc bật Trợ năng bên dưới."
        } else {
            "Accessibility service is not enabled. Long-press the hardware Power button to turn off your phone, or enable Accessibility below."
        }

        hidePowerMenuUnavailableHint()
    }

    private fun scheduleAutoPowerDialogIfNeeded(intent: Intent) {
        val autoPowerDialog = intent.getBooleanExtra(
            ExamGuardScheduler.EXTRA_AUTO_POWER_DIALOG,
            false
        )
        if (!autoPowerDialog || autoPowerTriggered) return
        if (!ExamPowerAccessibilityService.isRunning()) return

        autoPowerTriggered = true
        autoPowerRunnable?.let { mainHandler.removeCallbacks(it) }
        val runnable = Runnable {
            if (!isFinishing && !isDestroyed) {
                val opened = ExamPowerAccessibilityService.requestPowerDialog()
                if (!opened) {
                    showPowerMenuUnavailableHint()
                }
            }
        }
        autoPowerRunnable = runnable
        mainHandler.postDelayed(runnable, 400L)
    }

    private fun showPowerMenuUnavailableHint() {
        tvPowerFallbackHint.visibility = View.VISIBLE
        btnOpenAccessibilitySettings.visibility =
            if (ExamPowerAccessibilityService.isEnabled(this)) View.GONE else View.VISIBLE
    }

    private fun hidePowerMenuUnavailableHint() {
        tvPowerFallbackHint.visibility = View.GONE
        btnOpenAccessibilitySettings.visibility = View.GONE
    }

    private fun clearGuardNotifications() {
        if (guardId <= 0) return
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.cancel(ExamGuardScheduler.warnNotificationId(guardId))
        nm.cancel(ExamGuardScheduler.enforceNotificationId(guardId))
    }

    private fun configureLockScreenWindow() {
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            )
        }
    }

    private fun finishAndRemoveTaskSafely() {
        if (!isFinishing) {
            finishAndRemoveTask()
        }
    }

    override fun onDestroy() {
        autoPowerRunnable?.let { mainHandler.removeCallbacks(it) }
        autoPowerRunnable = null
        super.onDestroy()
    }
}
