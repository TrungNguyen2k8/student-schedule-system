package com.student.schedule

import android.Manifest
import android.app.Activity
import android.app.AlarmManager
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.Base64
import androidx.browser.customtabs.CustomTabsIntent
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.credentials.CreateCredentialResponse
import androidx.credentials.CreatePublicKeyCredentialRequest
import androidx.credentials.CreatePublicKeyCredentialResponse
import androidx.credentials.CredentialManager
import androidx.credentials.CredentialManagerCallback
import androidx.credentials.GetCredentialRequest
import androidx.credentials.GetCredentialResponse
import androidx.credentials.GetPublicKeyCredentialOption
import androidx.credentials.PublicKeyCredential
import androidx.credentials.exceptions.CreateCredentialCancellationException
import androidx.credentials.exceptions.CreateCredentialException
import androidx.credentials.exceptions.GetCredentialCancellationException
import androidx.credentials.exceptions.GetCredentialException
import androidx.credentials.exceptions.NoCredentialException
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.CancellationException
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

class MainActivity : FlutterActivity() {

    companion object {
        private const val CHANNEL_NAME = "com.student.schedule/alarms"
        private const val UPDATER_CHANNEL_NAME = "com.student.schedule/updater"
        private const val UPDATER_PROGRESS_CHANNEL_NAME = "com.student.schedule/updater_progress"
        private const val MYBK_SCRAPER_CHANNEL_NAME = "com.student.schedule/mybk_scraper"
        private const val OAUTH_CHANNEL_NAME = "com.student.schedule/oauth"
        private const val PROFILE_MEDIA_CHANNEL_NAME = "com.student.schedule/profile_media"
        private const val PASSKEY_CHANNEL_NAME = "com.student.schedule/passkey"
        private const val REQ_POST_NOTIFICATIONS = 4101
        private const val REQ_PICK_AVATAR = 4102
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val updateExecutor = Executors.newSingleThreadExecutor()
    private val mediaExecutor = Executors.newSingleThreadExecutor()
    private val alarmExecutor = Executors.newSingleThreadExecutor()
    private val downloadCancelled = AtomicBoolean(false)
    @Volatile
    private var progressSink: EventChannel.EventSink? = null
    private var activeMyBkScraper: MyBkWebViewScraper? = null
    private var pendingOAuthResult: MethodChannel.Result? = null
    private var oauthLaunched: Boolean = false
    private var oauthCancelRunnable: Runnable? = null
    private var pendingAvatarResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        AlarmSchedulerHelper.ensureNotificationChannels(this)
        ExamGuardScheduler.ensureNotificationChannels(this)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME)
            .setMethodCallHandler { call: MethodCall, result: MethodChannel.Result ->
                when (call.method) {
                    "replaceAllAlarmsAndGuards" -> {
                        try {
                            val rawAlarms = call.argument<List<*>>("alarms") ?: emptyList<Any?>()
                            val rawGuards = call.argument<List<*>>("examGuards") ?: emptyList<Any?>()

                            val alarmRecords = rawAlarms.mapNotNull { entry ->
                                val map = entry as? Map<*, *> ?: return@mapNotNull null
                                val alarmId = (map["alarmId"] as? Number)?.toInt() ?: 0
                                val triggerAtMillis = (map["triggerAtMillis"] as? Number)?.toLong() ?: 0L
                                if (alarmId <= 0 || triggerAtMillis <= 0L) return@mapNotNull null
                                val escalationDelayMinutes =
                                    (map["escalationDelayMinutes"] as? Number)?.toInt() ?: 10
                                AlarmRecord(
                                    alarmId = alarmId,
                                    scheduleId = (map["scheduleId"] as? String) ?: "",
                                    week = (map["week"] as? Number)?.toInt() ?: 0,
                                    subjectName = (map["subjectName"] as? String) ?: "Class",
                                    courseCode = (map["courseCode"] as? String) ?: "",
                                    room = (map["room"] as? String) ?: "",
                                    classTimeText = (map["classTimeText"] as? String) ?: "",
                                    tier1AtMillis = triggerAtMillis,
                                    tier2AtMillis = triggerAtMillis + escalationDelayMinutes * 60_000L,
                                    classStartMillis = (map["classStartMillis"] as? Number)?.toLong() ?: 0L,
                                    escalationDelayMinutes = escalationDelayMinutes
                                )
                            }

                            val guardRecords = rawGuards.mapNotNull { entry ->
                                val map = entry as? Map<*, *> ?: return@mapNotNull null
                                val guardId = (map["guardId"] as? Number)?.toInt() ?: 0
                                val enforceAtMillis = (map["enforceAtMillis"] as? Number)?.toLong() ?: 0L
                                val examEndMillis = (map["examEndMillis"] as? Number)?.toLong() ?: 0L
                                if (guardId <= 0 || enforceAtMillis <= 0L || examEndMillis <= 0L) {
                                    return@mapNotNull null
                                }
                                ExamGuardRecord(
                                    guardId = guardId,
                                    scheduleId = (map["scheduleId"] as? String) ?: "",
                                    week = (map["week"] as? Number)?.toInt() ?: 0,
                                    subjectName = (map["subjectName"] as? String) ?: "Exam",
                                    courseCode = (map["courseCode"] as? String) ?: "",
                                    room = (map["room"] as? String) ?: "",
                                    examTimeText = (map["examTimeText"] as? String) ?: "",
                                    warnAtMillis = (map["warnAtMillis"] as? Number)?.toLong() ?: 0L,
                                    enforceAtMillis = enforceAtMillis,
                                    examStartMillis = (map["examStartMillis"] as? Number)?.toLong() ?: 0L,
                                    examEndMillis = examEndMillis
                                )
                            }

                            val appCtx = applicationContext
                            alarmExecutor.execute {
                                try {
                                    AlarmSchedulerHelper.replaceAllAlarms(appCtx, alarmRecords)
                                    ExamGuardScheduler.replaceAllExamGuards(appCtx, guardRecords)
                                    mainHandler.post {
                                        result.success(true)
                                    }
                                } catch (e: Exception) {
                                    mainHandler.post {
                                        result.error("BATCH_SCHEDULE_ERROR", e.message, null)
                                    }
                                }
                            }
                        } catch (e: Exception) {
                            result.error("BATCH_SCHEDULE_ERROR", e.message, null)
                        }
                    }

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
                        ExamGuardScheduler.cancelAllExamGuards(this)
                        result.success(true)
                    }

                    "scheduleExamGuard" -> {
                        try {
                            val guardId = call.argument<Int>("guardId") ?: 0
                            val scheduleId = call.argument<String>("scheduleId") ?: ""
                            val week = call.argument<Int>("week") ?: 0
                            val subjectName = call.argument<String>("subjectName") ?: "Exam"
                            val courseCode = call.argument<String>("courseCode") ?: ""
                            val room = call.argument<String>("room") ?: ""
                            val examTimeText = call.argument<String>("examTimeText") ?: ""
                            val warnAtMillis =
                                (call.argument<Number>("warnAtMillis"))?.toLong() ?: 0L
                            val enforceAtMillis =
                                (call.argument<Number>("enforceAtMillis"))?.toLong() ?: 0L
                            val examStartMillis =
                                (call.argument<Number>("examStartMillis"))?.toLong() ?: 0L
                            val examEndMillis =
                                (call.argument<Number>("examEndMillis"))?.toLong() ?: 0L

                            if (guardId <= 0 || enforceAtMillis <= 0L || examEndMillis <= 0L) {
                                result.error(
                                    "INVALID_ARGS",
                                    "guardId, enforceAtMillis, and examEndMillis must be positive",
                                    null
                                )
                                return@setMethodCallHandler
                            }

                            val record = ExamGuardRecord(
                                guardId = guardId,
                                scheduleId = scheduleId,
                                week = week,
                                subjectName = subjectName,
                                courseCode = courseCode,
                                room = room,
                                examTimeText = examTimeText,
                                warnAtMillis = warnAtMillis,
                                enforceAtMillis = enforceAtMillis,
                                examStartMillis = examStartMillis,
                                examEndMillis = examEndMillis
                            )
                            ExamGuardScheduler.scheduleExamGuard(this, record)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SCHEDULE_EXAM_GUARD_ERROR", e.message, null)
                        }
                    }

                    "cancelExamGuard" -> {
                        val guardId = call.argument<Int>("guardId") ?: 0
                        if (guardId > 0) {
                            ExamGuardScheduler.cancelExamGuard(this, guardId)
                        }
                        result.success(true)
                    }

                    "cancelAllExamGuards" -> {
                        ExamGuardScheduler.cancelAllExamGuards(this)
                        result.success(true)
                    }

                    "checkPermissions" -> {
                        result.success(getPermissionStatusMap())
                    }

                    "requestPermissions" -> {
                        requestMissingPermissions()
                        result.success(getPermissionStatusMap())
                    }

                    "openDndSettings" -> {
                        val opened = try {
                            startActivity(Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS))
                            true
                        } catch (_: Exception) {
                            false
                        }
                        result.success(opened)
                    }

                    "openAccessibilitySettings" -> {
                        val opened = try {
                            startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                            true
                        } catch (_: Exception) {
                            false
                        }
                        result.success(opened)
                    }

                    "openPowerMenuNow" -> {
                        result.success(ExamPowerAccessibilityService.requestPowerDialog())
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

                    "authenticateMyBkProfile" -> {
                        val username = call.argument<String>("username")?.trim() ?: ""
                        val password = call.argument<String>("password") ?: ""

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
                        scraper.fetchProfile(
                            username = username,
                            password = password,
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

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, OAUTH_CHANNEL_NAME)
            .setMethodCallHandler { call: MethodCall, result: MethodChannel.Result ->
                when (call.method) {
                    "launchGoogleOAuth" -> {
                        val url = call.argument<String>("url")?.trim() ?: ""
                        if (url.isEmpty()) {
                            result.error("INVALID_ARGS", "url is required", null)
                            return@setMethodCallHandler
                        }
                        oauthCancelRunnable?.let { mainHandler.removeCallbacks(it) }
                        oauthCancelRunnable = null
                        pendingOAuthResult?.success(null)
                        pendingOAuthResult = result
                        oauthLaunched = true

                        val uri = Uri.parse(url)
                        try {
                            val customTabsIntent = CustomTabsIntent.Builder().build()
                            customTabsIntent.launchUrl(this, uri)
                        } catch (_: Exception) {
                            try {
                                startActivity(Intent(Intent.ACTION_VIEW, uri))
                            } catch (e: Exception) {
                                pendingOAuthResult = null
                                oauthLaunched = false
                                result.error(
                                    "OAUTH_LAUNCH_ERROR",
                                    e.message ?: "Unable to launch browser for Google sign-in",
                                    null
                                )
                            }
                        }
                    }

                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PROFILE_MEDIA_CHANNEL_NAME)
            .setMethodCallHandler { call: MethodCall, result: MethodChannel.Result ->
                when (call.method) {
                    "pickAvatarImage" -> {
                        pendingAvatarResult?.success(null)
                        pendingAvatarResult = result
                        val pickIntent = Intent(Intent.ACTION_GET_CONTENT).apply {
                            type = "image/*"
                            addCategory(Intent.CATEGORY_OPENABLE)
                        }
                        try {
                            @Suppress("DEPRECATION")
                            startActivityForResult(pickIntent, REQ_PICK_AVATAR)
                        } catch (e: Exception) {
                            pendingAvatarResult = null
                            result.error(
                                "PICK_AVATAR_ERROR",
                                e.message ?: "No image picker available",
                                null
                            )
                        }
                    }

                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PASSKEY_CHANNEL_NAME)
            .setMethodCallHandler { call: MethodCall, result: MethodChannel.Result ->
                when (call.method) {
                    "isPasskeySupported" -> {
                        result.success(Build.VERSION.SDK_INT >= Build.VERSION_CODES.P)
                    }

                    "createPasskey" -> {
                        val requestJson = call.argument<String>("requestJson") ?: ""
                        if (requestJson.isBlank()) {
                            result.error("PASSKEY_ERROR", "requestJson is required", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val credentialManager = CredentialManager.create(this)
                            val request = CreatePublicKeyCredentialRequest(requestJson)
                            credentialManager.createCredentialAsync(
                                this,
                                request,
                                null,
                                ContextCompat.getMainExecutor(this),
                                object :
                                    CredentialManagerCallback<CreateCredentialResponse, CreateCredentialException> {
                                    override fun onResult(res: CreateCredentialResponse) {
                                        if (res is CreatePublicKeyCredentialResponse) {
                                            result.success(res.registrationResponseJson)
                                        } else {
                                            result.error(
                                                "PASSKEY_ERROR",
                                                "Unexpected passkey creation response",
                                                null
                                            )
                                        }
                                    }

                                    override fun onError(e: CreateCredentialException) {
                                        when (e) {
                                            is CreateCredentialCancellationException -> {
                                                result.error(
                                                    "CANCELLED",
                                                    e.message ?: "Cancelled",
                                                    null
                                                )
                                            }

                                            else -> {
                                                result.error(
                                                    "PASSKEY_ERROR",
                                                    e.message ?: e.type,
                                                    null
                                                )
                                            }
                                        }
                                    }
                                }
                            )
                        } catch (e: Exception) {
                            result.error(
                                "PASSKEY_ERROR",
                                e.message ?: "Passkey creation failed",
                                null
                            )
                        }
                    }

                    "getPasskey" -> {
                        val requestJson = call.argument<String>("requestJson") ?: ""
                        if (requestJson.isBlank()) {
                            result.error("PASSKEY_ERROR", "requestJson is required", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val credentialManager = CredentialManager.create(this)
                            val request = GetCredentialRequest(
                                listOf(GetPublicKeyCredentialOption(requestJson))
                            )
                            credentialManager.getCredentialAsync(
                                this,
                                request,
                                null,
                                ContextCompat.getMainExecutor(this),
                                object :
                                    CredentialManagerCallback<GetCredentialResponse, GetCredentialException> {
                                    override fun onResult(res: GetCredentialResponse) {
                                        val cred = res.credential
                                        if (cred is PublicKeyCredential) {
                                            result.success(cred.authenticationResponseJson)
                                        } else {
                                            result.error(
                                                "PASSKEY_ERROR",
                                                "Unexpected credential type",
                                                null
                                            )
                                        }
                                    }

                                    override fun onError(e: GetCredentialException) {
                                        when (e) {
                                            is GetCredentialCancellationException -> {
                                                result.error(
                                                    "CANCELLED",
                                                    e.message ?: "Cancelled",
                                                    null
                                                )
                                            }

                                            is NoCredentialException -> {
                                                result.error(
                                                    "NO_CREDENTIAL",
                                                    e.message ?: "No passkey found on this device",
                                                    null
                                                )
                                            }

                                            else -> {
                                                result.error(
                                                    "PASSKEY_ERROR",
                                                    e.message ?: "Passkey sign-in failed",
                                                    null
                                                )
                                            }
                                        }
                                    }
                                }
                            )
                        } catch (e: Exception) {
                            result.error(
                                "PASSKEY_ERROR",
                                e.message ?: "Passkey sign-in failed",
                                null
                            )
                        }
                    }

                    else -> result.notImplemented()
                }
            }

        handleOAuthIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleOAuthIntent(intent)
    }

    override fun onResume() {
        super.onResume()
        if (handleOAuthIntent(intent)) {
            return
        }
        if (oauthLaunched && pendingOAuthResult != null) {
            oauthCancelRunnable?.let { mainHandler.removeCallbacks(it) }
            val runnable = Runnable {
                val pending = pendingOAuthResult
                if (pending != null) {
                    pendingOAuthResult = null
                    oauthLaunched = false
                    pending.success(null)
                }
            }
            oauthCancelRunnable = runnable
            mainHandler.postDelayed(runnable, 450L)
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQ_PICK_AVATAR) return

        val pending = pendingAvatarResult
        pendingAvatarResult = null
        if (pending == null) return

        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            pending.success(null)
            return
        }

        val appCtx = applicationContext
        mediaExecutor.execute {
            val encoded = encodeAvatarDataUrl(appCtx, uri)
            mainHandler.post {
                pending.success(encoded)
            }
        }
    }

    private fun handleOAuthIntent(targetIntent: Intent?): Boolean {
        val data = targetIntent?.data ?: return false
        if (data.scheme.equals("bkcal", ignoreCase = true) &&
            data.host.equals("auth", ignoreCase = true)
        ) {
            oauthCancelRunnable?.let { mainHandler.removeCallbacks(it) }
            oauthCancelRunnable = null
            oauthLaunched = false
            val pending = pendingOAuthResult
            if (pending != null) {
                pendingOAuthResult = null
                pending.success(data.toString())
            }
            return true
        }
        return false
    }

    private fun encodeAvatarDataUrl(ctx: Context, uri: Uri): String? {
        return try {
            val boundsOpts = BitmapFactory.Options().apply {
                inJustDecodeBounds = true
            }
            ctx.contentResolver.openInputStream(uri)?.use { stream ->
                BitmapFactory.decodeStream(stream, null, boundsOpts)
            }
            val srcW = boundsOpts.outWidth
            val srcH = boundsOpts.outHeight
            if (srcW <= 0 || srcH <= 0) return null

            var sampleSize = 1
            while ((srcW / sampleSize) >= 512 && (srcH / sampleSize) >= 512) {
                sampleSize *= 2
            }

            val decodeOpts = BitmapFactory.Options().apply {
                inSampleSize = sampleSize
            }
            var bitmap = ctx.contentResolver.openInputStream(uri)?.use { stream ->
                BitmapFactory.decodeStream(stream, null, decodeOpts)
            } ?: return null

            val orientation = try {
                ctx.contentResolver.openInputStream(uri)?.use { stream ->
                    ExifInterface(stream).getAttributeInt(
                        ExifInterface.TAG_ORIENTATION,
                        ExifInterface.ORIENTATION_NORMAL
                    )
                } ?: ExifInterface.ORIENTATION_NORMAL
            } catch (_: Exception) {
                ExifInterface.ORIENTATION_NORMAL
            }

            val rotationDegrees = when (orientation) {
                ExifInterface.ORIENTATION_ROTATE_90 -> 90f
                ExifInterface.ORIENTATION_ROTATE_180 -> 180f
                ExifInterface.ORIENTATION_ROTATE_270 -> 270f
                else -> 0f
            }
            if (rotationDegrees != 0f) {
                val matrix = Matrix().apply { postRotate(rotationDegrees) }
                val rotated = Bitmap.createBitmap(
                    bitmap,
                    0,
                    0,
                    bitmap.width,
                    bitmap.height,
                    matrix,
                    true
                )
                if (rotated !== bitmap) {
                    bitmap.recycle()
                    bitmap = rotated
                }
            }

            val size = minOf(bitmap.width, bitmap.height)
            val offsetX = (bitmap.width - size) / 2
            val offsetY = (bitmap.height - size) / 2
            val cropped = Bitmap.createBitmap(bitmap, offsetX, offsetY, size, size)
            if (cropped !== bitmap) {
                bitmap.recycle()
            }
            val scaled = if (cropped.width != 256 || cropped.height != 256) {
                Bitmap.createScaledBitmap(cropped, 256, 256, true).also {
                    if (it !== cropped) cropped.recycle()
                }
            } else {
                cropped
            }

            val baos = ByteArrayOutputStream()
            scaled.compress(Bitmap.CompressFormat.JPEG, 82, baos)
            scaled.recycle()

            "data:image/jpeg;base64," + Base64.encodeToString(baos.toByteArray(), Base64.NO_WRAP)
        } catch (_: Exception) {
            null
        }
    }

    override fun onDestroy() {
        oauthCancelRunnable?.let { mainHandler.removeCallbacks(it) }
        oauthCancelRunnable = null
        pendingOAuthResult = null
        pendingAvatarResult = null
        activeMyBkScraper?.cancel()
        activeMyBkScraper = null
        updateExecutor.shutdownNow()
        mediaExecutor.shutdownNow()
        alarmExecutor.shutdownNow()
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
            "allGranted" to (notificationsGranted && exactAlarmGranted && fullScreenGranted),
            "dndAccess" to ExamGuardScheduler.isDndAccessGranted(this),
            "powerMenuAccessibility" to ExamPowerAccessibilityService.isEnabled(this)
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
