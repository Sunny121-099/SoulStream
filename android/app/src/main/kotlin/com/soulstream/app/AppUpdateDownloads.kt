package com.soulstream.app

import android.app.Activity
import android.app.DownloadManager
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.content.FileProvider
import java.io.File
import java.net.URL
import java.security.MessageDigest
import javax.net.ssl.HttpsURLConnection

internal class AppUpdateDownloads(private val activity: Activity) {
    private val app = activity.applicationContext
    private val prefs = app.getSharedPreferences("soulstream_updates", Activity.MODE_PRIVATE)
    private val apk = File(app.filesDir, "updates/soulstream.apk")
    private val installedVersion get() =
        app.packageManager.getPackageInfo(app.packageName, 0).versionName

    companion object {
        // Keep the official signing identity across a username change.
        private const val officialSigner =
            "960df3587579ff93c857cf1b6f67af0026682a3f883f5fba0c8b0a64b6896fb4"
        private const val maxBytes = 300L * 1024 * 1024
        @Volatile private var transfer: Map<String, Any>? = null
    }

    @Synchronized
    fun start(url: String) {
        // Private side-by-side previews must never install the production APK.
        require(app.packageName == "com.soulstream.app")
        val tag = requireNotNull(AppUpdateUrlPolicy.stableTag(url))
        if (transfer?.get("state") == "downloading") return
        val version = installedVersion
        if (status()["state"] == "ready" && prefs.getString("url", null) == url) return
        val legacyJob = prefs.getLong("id", -1)
        if (legacyJob >= 0) {
            app.getSystemService(DownloadManager::class.java).remove(legacyJob)
            prefs.edit().remove("id").apply()
        }

        val destination = apk
        val preferences = prefs
        transfer = mapOf("state" to "downloading")
        Thread {
            val partial = File(destination.parentFile, ".staged.apk")
            try {
                destination.parentFile?.mkdirs()
                download(URL(url), partial, tag)
                require(verifiedArchive(partial, tag))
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

    private fun verifiedArchive(file: File, tag: String): Boolean {
        @Suppress("DEPRECATION")
        val flags = if (Build.VERSION.SDK_INT >= 28)
            PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES
        @Suppress("DEPRECATION")
        val archive = app.packageManager.getPackageArchiveInfo(file.absolutePath, flags)
            ?: return false
        if (archive.packageName != "com.soulstream.app" ||
            archive.versionName != tag.removePrefix("v")) return false
        @Suppress("DEPRECATION")
        val signers = if (Build.VERSION.SDK_INT >= 28)
            archive.signingInfo?.apkContentsSigners else archive.signatures
        val signer = signers?.singleOrNull() ?: return false
        return MessageDigest.getInstance("SHA-256").digest(signer.toByteArray())
            .joinToString("") { "%02x".format(it.toInt() and 0xff) } == officialSigner
    }

    private fun download(initialUrl: URL, file: File, tag: String) {
        require(tag == AppUpdateUrlPolicy.stableTag(initialUrl.toExternalForm()))
        var url = initialUrl
        repeat(5) {
            require(AppUpdateUrlPolicy.allowed(url, tag))
            val connection = url.openConnection() as HttpsURLConnection
            try {
                connection.connectTimeout = 15_000
                connection.readTimeout = 20_000
                connection.instanceFollowRedirects = false
                connection.setRequestProperty("User-Agent", "SoulStream")
                val response = connection.responseCode
                if (response in 301..303 || response == 307 || response == 308) {
                    val target = URL(url, connection.getHeaderField("Location") ?: error("Missing redirect"))
                    require(AppUpdateUrlPolicy.allowedRedirect(url, target, tag))
                    url = target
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
        if (app.packageName != "com.soulstream.app") return mapOf("state" to "idle")
        transfer?.let { return it }
        val url = prefs.getString("url", null)
        if (url != null && AppUpdateUrlPolicy.stableTag(url) != null &&
            prefs.getString("installedVersion", null) == installedVersion && apk.isFile) {
            return mapOf("state" to "ready", "url" to url)
        }
        return mapOf("state" to "idle")
    }

    fun install() {
        require(app.packageName == "com.soulstream.app")
        require(status()["state"] == "ready")
        val tag = requireNotNull(AppUpdateUrlPolicy.stableTag(
            requireNotNull(prefs.getString("url", null))))
        require(verifiedArchive(apk, tag))
        val uri = FileProvider.getUriForFile(activity, "${app.packageName}.updates", apk)
        activity.startActivity(
            Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, "application/vnd.android.package-archive")
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        )
    }
}
