package com.student.schedule

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.CancellationException
import java.util.concurrent.atomic.AtomicBoolean

object AppUpdateHelper {

    private const val UPDATES_DIR_NAME = "updates"
    private const val APK_MIME_TYPE = "application/vnd.android.package-archive"
    private const val DOWNLOAD_BUFFER_BYTES = 16 * 1024
    private const val CONNECT_TIMEOUT_MS = 10_000
    private const val READ_TIMEOUT_MS = 20_000
    private const val PROGRESS_EMIT_INTERVAL_MS = 120L
    private const val MAX_REDIRECTS = 6
    private val NON_ALNUM_REGEX = Regex("[^A-Za-z0-9._-]")

    fun getVersionName(context: Context): String {
        return try {
            val pm = context.packageManager
            val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.getPackageInfo(context.packageName, PackageManager.PackageInfoFlags.of(0))
            } else {
                @Suppress("DEPRECATION")
                pm.getPackageInfo(context.packageName, 0)
            }
            info.versionName ?: "1.0.0"
        } catch (_: Exception) {
            "1.0.0"
        }
    }

    fun canRequestPackageInstalls(context: Context): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.packageManager.canRequestPackageInstalls()
        } else {
            true
        }
    }

    fun openUnknownSourcesSettings(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val intent = Intent(
            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
            Uri.parse("package:${context.packageName}")
        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            context.startActivity(intent)
        } catch (_: Exception) {
        }
    }

    fun installApk(context: Context, apkFilePath: String) {
        val apkFile = File(apkFilePath)
        if (!apkFile.exists()) {
            throw IOException("Downloaded APK file not found")
        }
        val apkUri = FileProvider.getUriForFile(
            context,
            "${context.packageName}.fileprovider",
            apkFile
        )
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(apkUri, APK_MIME_TYPE)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        context.startActivity(intent)
    }

    fun downloadApk(
        context: Context,
        urlString: String,
        versionName: String,
        expectedBytes: Long,
        currentVersion: String,
        cancelled: AtomicBoolean,
        onProgress: (downloadedBytes: Long, totalBytes: Long, percent: Int) -> Unit
    ): File {
        val updatesDir = File(context.cacheDir, UPDATES_DIR_NAME)
        if (!updatesDir.exists() && !updatesDir.mkdirs()) {
            throw IOException("Unable to create update cache folder")
        }

        // Clean stale APKs or partial downloads before downloading a new release
        updatesDir.listFiles()?.forEach { file ->
            if (file.isFile) {
                file.delete()
            }
        }

        val safeVersion = versionName.trim()
            .removePrefix("v")
            .removePrefix("V")
            .replace(NON_ALNUM_REGEX, "_")
            .ifBlank { "latest" }
        val partFile = File(updatesDir, "StudentSchedule-$safeVersion.apk.part")
        val finalFile = File(updatesDir, "StudentSchedule-$safeVersion.apk")

        var connection: HttpURLConnection? = null
        try {
            connection = openHttpsConnection(
                urlString = urlString,
                userAgent = "StudentSchedule/$currentVersion",
                accept = "application/vnd.android.package-archive, application/octet-stream"
            )

            val responseCode = connection.responseCode
            if (responseCode != HttpURLConnection.HTTP_OK) {
                throw IOException("Download failed (HTTP $responseCode)")
            }

            val contentLength = connection.contentLengthLong
            val expectedTotal = when {
                contentLength > 0L -> contentLength
                expectedBytes > 0L -> expectedBytes
                else -> -1L
            }

            var downloaded = 0L
            var lastReportedPercent = -1
            var lastReportMs = 0L

            connection.inputStream.use { input ->
                FileOutputStream(partFile).use { output ->
                    val buffer = ByteArray(DOWNLOAD_BUFFER_BYTES)
                    while (true) {
                        if (cancelled.get()) {
                            throw CancellationException("Download cancelled")
                        }
                        val read = input.read(buffer)
                        if (read == -1) break

                        output.write(buffer, 0, read)
                        downloaded += read

                        val percent = if (expectedTotal > 0L) {
                            ((downloaded * 100L) / expectedTotal).toInt().coerceIn(0, 100)
                        } else {
                            0
                        }
                        val now = System.currentTimeMillis()
                        if (percent != lastReportedPercent || now - lastReportMs >= PROGRESS_EMIT_INTERVAL_MS) {
                            lastReportedPercent = percent
                            lastReportMs = now
                            onProgress(downloaded, expectedTotal.coerceAtLeast(downloaded), percent)
                        }
                    }
                    output.flush()
                }
            }

            if (cancelled.get()) {
                throw CancellationException("Download cancelled")
            }
            if (downloaded <= 0L) {
                partFile.delete()
                throw IOException("Downloaded update file is empty")
            }
            if (contentLength > 0L && downloaded != contentLength) {
                partFile.delete()
                throw IOException("Download was interrupted before completion")
            }

            if (finalFile.exists()) {
                finalFile.delete()
            }
            if (!partFile.renameTo(finalFile)) {
                partFile.copyTo(finalFile, overwrite = true)
                partFile.delete()
            }

            onProgress(downloaded, downloaded, 100)
            return finalFile
        } catch (e: Exception) {
            partFile.delete()
            throw e
        } finally {
            connection?.disconnect()
        }
    }

    private fun openHttpsConnection(
        urlString: String,
        userAgent: String,
        accept: String
    ): HttpURLConnection {
        var currentUrl = urlString
        repeat(MAX_REDIRECTS) {
            if (!currentUrl.startsWith("https://", ignoreCase = true)) {
                throw IOException("Refusing non-HTTPS update URL")
            }

            val conn = (URL(currentUrl).openConnection() as HttpURLConnection).apply {
                instanceFollowRedirects = false
                connectTimeout = CONNECT_TIMEOUT_MS
                readTimeout = READ_TIMEOUT_MS
                requestMethod = "GET"
                setRequestProperty("User-Agent", userAgent)
                setRequestProperty("Accept", accept)
            }

            val code = conn.responseCode
            if (code == HttpURLConnection.HTTP_MOVED_PERM ||
                code == HttpURLConnection.HTTP_MOVED_TEMP ||
                code == HttpURLConnection.HTTP_SEE_OTHER ||
                code == 307 ||
                code == 308
            ) {
                val location = conn.getHeaderField("Location")
                conn.disconnect()
                if (location.isNullOrBlank()) {
                    throw IOException("Redirect response missing Location header")
                }
                currentUrl = URL(URL(currentUrl), location).toString()
            } else {
                return conn
            }
        }
        throw IOException("Too many redirects while contacting update server")
    }
}
