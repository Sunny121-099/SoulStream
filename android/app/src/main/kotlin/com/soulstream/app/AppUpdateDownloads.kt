package com.soulstream.app

import android.app.Activity
import android.app.DownloadManager
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.content.FileProvider
import java.io.File
import java.io.IOException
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

    private class UpdateFailure(val reason: String) : IOException(reason)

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
        transfer = mapOf("state" to "downloading", "url" to url)
        Thread {
            val partial = File(destination.parentFile, ".staged.apk")
            try {
                destination.parentFile?.mkdirs()
                if ((destination.parentFile?.usableSpace ?: 0L) < 1L) {
                    throw UpdateFailure("storage")
                }
                downloadWithRetry(URL(url), partial, tag)
                if (!verifiedArchive(partial, tag)) throw UpdateFailure("verification")
                if (!partial.renameTo(destination)) throw UpdateFailure("storage")
                preferences.edit().putString("url", url)
                    .putString("installedVersion", version).apply()
                transfer = null
            } catch (failure: Exception) {
                val reason = (failure as? UpdateFailure)?.reason ?: "network"
                transfer = mapOf("state" to "failed", "reason" to reason, "url" to url)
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

    private fun downloadWithRetry(initialUrl: URL, file: File, tag: String) {
        repeat(3) { attempt ->
            file.delete()
            try {
                transfer = mapOf("state" to "downloading", "received" to 0L,
                    "url" to initialUrl.toExternalForm())
                download(initialUrl, file, tag)
                return
            } catch (failure: IOException) {
                // Retry transport failures only. Never retry policy, storage,
                // HTTP permission or archive-validation errors automatically.
                if (failure is UpdateFailure || attempt == 2) throw failure
                Thread.sleep(1000L * (attempt + 1))
            }
        }
    }

    private fun download(initialUrl: URL, file: File, tag: String) {
        require(tag == AppUpdateUrlPolicy.stableTag(initialUrl.toExternalForm()))
        var url = initialUrl
        repeat(5) {
            require(AppUpdateUrlPolicy.allowed(url, tag))
            val connection = url.openConnection() as HttpsURLConnection
            try {
                connection.connectTimeout = 20_000
                connection.readTimeout = 45_000
                connection.instanceFollowRedirects = false
                connection.setRequestProperty("User-Agent", "SoulStream")
                val response = connection.responseCode
                if (response in 301..303 || response == 307 || response == 308) {
                    val target = URL(url, connection.getHeaderField("Location") ?: error("Missing redirect"))
                    require(AppUpdateUrlPolicy.allowedRedirect(url, target, tag))
                    url = target
                    return@repeat
                }
                if (response != 200) {
                    if (response == 408 || response == 429 || response >= 500)
                        throw IOException("Temporary download failure")
                    throw UpdateFailure("network")
                }
                val total = connection.contentLengthLong
                if (total > maxBytes) throw UpdateFailure("verification")
                if (total > 0 && total > (file.parentFile?.usableSpace ?: 0L))
                    throw UpdateFailure("storage")
                try {
                    connection.inputStream.use { input ->
                        file.outputStream().use { output ->
                            AppUpdateTransfer.copy(input, output, total, maxBytes) { received ->
                                transfer = mapOf(
                                    "state" to "downloading", "received" to received, "total" to total,
                                    "url" to initialUrl.toExternalForm()
                                )
                            }
                        }
                    }
                } catch (_: AppUpdateTransfer.Oversize) {
                    throw UpdateFailure("verification")
                } catch (_: AppUpdateTransfer.StorageFailure) {
                    throw UpdateFailure("storage")
                }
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
