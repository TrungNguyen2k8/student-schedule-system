package com.student.schedule

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.CancellationException
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

class MainActivity : FlutterActivity() {

    companion object {
        private const val CHANNEL_NAME = "com.student.schedule/alarms"
        private const val UPDATER_CHANNEL_NAME = "com.student.schedule/updater"
        private const val UPDATER_PROGRESS_CHANNEL_NAME = "com.student.schedule/updater_progress"
        private const val MYBK_SCRAPER_CHANNEL_NAME = "com.student.schedule/mybk_scraper"
        private const val REQ_POST_NOTIFICATIONS = 4101
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val updateExecutor = Executors.newSingleThreadExecutor()
    private val downloadCancelled = AtomicBoolean(false)
    @Volatile
    private var progressSink: EventChannel.EventSink? = null
    private var activeMyBkScraper: MyBkWebViewScraper? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        AlarmSchedulerHelper.ensureNotificationChannels(this)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME)
            .setMethodCallHandler { call: MethodCall, result: MethodChannel.Result ->
                when (call.method) {
                    "scheduleTwoTierAlarm" -> {
                        try {
                            val alarmId = call.argument<Int>("alarmId") ?: 0
                            val scheduleId = call.argument<String>("scheduleId") ?: ""
                            val week = call.argument<Int>("week") ?: 0
                            val subjectName = call.argument<String>("subjectName") ?: "Class"
                            val courseCode = call.argument<String>("courseCode") ?: ""
                            val room = call.argument<String>("room") ?: ""
                            val classTimeText = call.argument<String>("classTimeText") ?: ""
                            val triggerAtMillis =
                                (call.argument<Number>("triggerAtMillis"))?.toLong() ?: 0L
                            val classStartMillis =
                                (call.argument<Number>("classStartMillis"))?.toLong() ?: 0L
                            val escalationDelayMinutes =
                                call.argument<Int>("escalationDelayMinutes") ?: 10

                            if (alarmId <= 0 || triggerAtMillis <= 0L) {
                                result.error(
                                    "INVALID_ARGS",
                                    "alarmId and triggerAtMillis must be positive",
                                    null
                                )
                                return@setMethodCallHandler
                            }

                            val record = AlarmRecord(
                                alarmId = alarmId,
                                scheduleId = scheduleId,
                                week = week,
                                subjectName = subjectName,
                                courseCode = courseCode,
                                room = room,
                                classTimeText = classTimeText,
                                tier1AtMillis = triggerAtMillis,
                                tier2AtMillis = triggerAtMillis + escalationDelayMinutes * 60_000L,
                                classStartMillis = classStartMillis,
                                escalationDelayMinutes = escalationDelayMinutes
                            )
                            AlarmSchedulerHelper.scheduleTwoTierAlarm(this, record)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SCHEDULE_ERROR", e.message, null)
                        }
                    }

                    "cancelAlarm" -> {
                        val alarmId = call.argument<Int>("alarmId") ?: 0
                        if (alarmId > 0) {
                            AlarmSchedulerHelper.cancelAlarm(this, alarmId)
                        }
                        result.success(true)
                    }

                    "cancelAllAlarms" -> {
                        AlarmSchedulerHelper.cancelAllAlarms(this)
                        result.success(true)
                    }

                    "checkPermissions" -> {
                        result.success(getPermissionStatusMap())
                    }

                    "requestPermissions" -> {
                        requestMissingPermissions()
                        result.success(getPermissionStatusMap())
                    }

                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, UPDATER_PROGRESS_CHANNEL_NAME)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    progressSink = events
                }

                override fun onCancel(arguments: Any?) {
                    progressSink = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UPDATER_CHANNEL_NAME)
            .setMethodCallHandler { call: MethodCall, result: MethodChannel.Result ->
                when (call.method) {
                    "getAppVersion" -> {
                        result.success(AppUpdateHelper.getVersionName(this))
                    }

                    "canRequestPackageInstalls" -> {
                        result.success(AppUpdateHelper.canRequestPackageInstalls(this))
                    }

                    "openUnknownSourcesSettings" -> {
                        AppUpdateHelper.openUnknownSourcesSettings(this)
                        result.success(true)
                    }

                    "cancelDownload" -> {
                        downloadCancelled.set(true)
                        result.success(true)
                    }

                    "downloadApk" -> {
                        val url = call.argument<String>("url") ?: ""
                        val versionName = call.argument<String>("versionName") ?: "latest"
                        val expectedBytes =
                            (call.argument<Number>("expectedBytes"))?.toLong() ?: 0L
                        val currentVersion =
                            call.argument<String>("currentVersion")
                                ?: AppUpdateHelper.getVersionName(this)

                        if (url.isBlank()) {
                            result.error("INVALID_ARGS", "url is required", null)
                            return@setMethodCallHandler
                        }

                        downloadCancelled.set(false)
                        val appCtx = applicationContext
                        updateExecutor.execute {
                            try {
                                val file = AppUpdateHelper.downloadApk(
                                    context = appCtx,
                                    urlString = url,
                                    versionName = versionName,
                                    expectedBytes = expectedBytes,
                                    currentVersion = currentVersion,
                                    cancelled = downloadCancelled,
                                ) { downloaded, total, percent ->
                                    mainHandler.post {
                                        progressSink?.success(
                                            mapOf(
                                                "downloadedBytes" to downloaded,
                                                "totalBytes" to total,
                                                "percent" to percent,
                                            )
                                        )
                                    }
                                }
                                mainHandler.post {
                                    result.success(file.absolutePath)
                                }
                            } catch (e: CancellationException) {
                                mainHandler.post {
                                    result.error("CANCELLED", "Download cancelled", null)
                                }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error(
                                        "DOWNLOAD_ERROR",
                                        e.message ?: "Download failed",
                                        null
                                    )
                                }
                            }
                        }
                    }

                    "installApk" -> {
                        val filePath = call.argument<String>("filePath") ?: ""
                        if (filePath.isBlank()) {
                            result.error("INVALID_ARGS", "filePath is required", null)
                            return@setMethodCallHandler
                        }
                        if (!AppUpdateHelper.canRequestPackageInstalls(this)) {
                            result.success(
                                mapOf(
                                    "started" to false,
                                    "needsPermission" to true,
                                )
                            )
                            return@setMethodCallHandler
                        }
                        try {
                            AppUpdateHelper.installApk(this, filePath)
                            result.success(
                                mapOf(
                                    "started" to true,
                                    "needsPermission" to false,
                                )
                            )
                        } catch (e: Exception) {
                            result.error("INSTALL_ERROR", e.message ?: "Install failed", null)
                        }
                    }

                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, MYBK_SCRAPER_CHANNEL_NAME)
            .setMethodCallHandler { call: MethodCall, result: MethodChannel.Result ->
                when (call.method) {
                    "scrapeMyBk" -> {
                        val username = call.argument<String>("username")?.trim() ?: ""
                        val password = call.argument<String>("password") ?: ""
                        val semester = call.argument<String>("semester")

                        if (username.isEmpty() || password.isEmpty()) {
                            result.error(
                                "INVALID_ARGS",
                                "HCMUT username and password are required.",
                                null
                            )
                            return@setMethodCallHandler
                        }

                        activeMyBkScraper?.cancel()
                        val scraper = MyBkWebViewScraper(this)
                        activeMyBkScraper = scraper
                        scraper.scrape(
                            username = username,
                            password = password,
                            semester = semester,
                            onSuccess = { payload ->
                                if (activeMyBkScraper === scraper) {
                                    activeMyBkScraper = null
                                }
                                result.success(payload)
                            },
                            onError = { code, message ->
                                if (activeMyBkScraper === scraper) {
                                    activeMyBkScraper = null
                                }
                                result.error(code, message, null)
                            }
                        )
                    }

                    "cancelScrape" -> {
                        activeMyBkScraper?.cancel()
                        activeMyBkScraper = null
                        result.success(true)
                    }

                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        activeMyBkScraper?.cancel()
        activeMyBkScraper = null
        updateExecutor.shutdownNow()
        super.onDestroy()
    }

    private fun getPermissionStatusMap(): Map<String, Boolean> {
        val notificationsGranted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.POST_NOTIFICATIONS
            ) == PackageManager.PERMISSION_GRANTED
        } else {
            true
        }

        val exactAlarmGranted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val am = getSystemService(Context.ALARM_SERVICE) as AlarmManager
            am.canScheduleExactAlarms()
        } else {
            true
        }

        val fullScreenGranted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.canUseFullScreenIntent()
        } else {
            true
        }

        return mapOf(
            "notifications" to notificationsGranted,
            "exactAlarm" to exactAlarmGranted,
            "fullScreenIntent" to fullScreenGranted,
            "allGranted" to (notificationsGranted && exactAlarmGranted && fullScreenGranted)
        )
    }

    private fun requestMissingPermissions() {
        val status = getPermissionStatusMap()
        if (status["notifications"] == false &&
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU
        ) {
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                REQ_POST_NOTIFICATIONS
            )
        }

        if (status["exactAlarm"] == false &&
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.S
        ) {
            val intent = Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM).apply {
                data = Uri.parse("package:$packageName")
            }
            try {
                startActivity(intent)
            } catch (_: Exception) {
            }
        } else if (status["fullScreenIntent"] == false &&
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE
        ) {
            val intent = Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT).apply {
                data = Uri.parse("package:$packageName")
            }
            try {
                startActivity(intent)
            } catch (_: Exception) {
            }
        }
    }
}
