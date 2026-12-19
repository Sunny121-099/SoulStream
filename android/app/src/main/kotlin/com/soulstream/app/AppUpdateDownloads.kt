package com.soulstream.app

import android.app.Activity
import android.app.DownloadManager
import android.content.Intent
import androidx.core.content.FileProvider
import java.io.File
import java.net.URL
import javax.net.ssl.HttpsURLConnection

internal class AppUpdateDownloads(private val activity: Activity) {
    private val app = activity.applicationContext
    private val prefs = app.getSharedPreferences("soulstream_updates", Activity.MODE_PRIVATE)
    private val apk = File(app.filesDir, "updates/soulstream.apk")
    private val installedVersion get() =
        app.packageManager.getPackageInfo(app.packageName, 0).versionName

    companion object {
        private val allowedUrl = Regex(
            """https://github\.com/Sunny121-099/SoulStream/releases/download/v\d+\.\d+\.\d+/app-release\.apk"""
        )
        private val downloadHosts = setOf(
            "github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com"
        )
        private const val maxBytes = 300L * 1024 * 1024
        @Volatile private var transfer: Map<String, Any>? = null
    }

    @Synchronized
    fun start(url: String) {
        require(allowedUrl.matches(url))
        if (transfer?.get("state") == "downloading") return
        val version = installedVersion
        if (status()["state"] == "ready" && prefs.getString("url", null) == url) return
        val legacyJob = prefs.getLong("id", -1)
        if (legacyJob >= 0) {
            app.getSystemService(DownloadManager::class.java).remove(legacyJob)
            prefs.edit().remove("id").apply()
        }

        val packageManager = app.packageManager
        val destination = apk
        val preferences = prefs
        transfer = mapOf("state" to "downloading")
        Thread {
            val partial = File(destination.parentFile, ".staged.apk")
            try {
                destination.parentFile?.mkdirs()
                download(URL(url), partial)
                val archive = packageManager.getPackageArchiveInfo(partial.absolutePath, 0)
                require(archive?.packageName == "com.soulstream.app")
                require(partial.renameTo(destination))
                preferences.edit().putString("url", url)
                    .putString("installedVersion", version).apply()
                transfer = null
            } catch (_: Exception) {
                transfer = mapOf("state" to "failed")
            } finally {
                partial.delete()
            }
        }.start()
    }

    private fun download(initialUrl: URL, file: File) {
        var url = initialUrl
        repeat(5) {
            require(url.protocol == "https" && url.host in downloadHosts &&
                (url.port == -1 || url.port == 443) && url.userInfo == null)
            val connection = url.openConnection() as HttpsURLConnection
            try {
                connection.connectTimeout = 15_000
                connection.readTimeout = 20_000
                connection.instanceFollowRedirects = false
                connection.setRequestProperty("User-Agent", "SoulStream")
                val response = connection.responseCode
                if (response in 301..303 || response == 307 || response == 308) {
                    url = URL(url, connection.getHeaderField("Location") ?: error("Missing redirect"))
                    return@repeat
                }
                require(response == 200)
                val total = connection.contentLengthLong
                require(total <= maxBytes)
                var received = 0L
                var reported = 0L
                connection.inputStream.use { input ->
                    file.outputStream().use { output ->
                        val buffer = ByteArray(64 * 1024)
                        while (true) {
                            val read = input.read(buffer)
                            if (read < 0) break
                            received += read
                            require(received <= maxBytes)
                            output.write(buffer, 0, read)
                            if (received - reported >= 256 * 1024) {
                                reported = received
                                transfer = mapOf(
                                    "state" to "downloading", "received" to received, "total" to total
                                )
                            }
                        }
                    }
                }
                require(received > 0 && (total < 0 || received == total))
                return
            } finally {
                connection.disconnect()
            }
        }
        error("Too many redirects")
    }

    fun status(): Map<String, Any> {
        transfer?.let { return it }
        val url = prefs.getString("url", null)
        if (url != null && allowedUrl.matches(url) &&
            prefs.getString("installedVersion", null) == installedVersion && apk.isFile) {
            return mapOf("state" to "ready", "url" to url)
        }
        return mapOf("state" to "idle")
    }

    fun install() {
        require(status()["state"] == "ready")
        val uri = FileProvider.getUriForFile(activity, "${app.packageName}.updates", apk)
        activity.startActivity(
            Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, "application/vnd.android.package-archive")
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        )
    }
}
