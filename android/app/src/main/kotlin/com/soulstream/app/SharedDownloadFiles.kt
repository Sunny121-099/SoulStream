package com.soulstream.app

import android.app.Activity
import android.content.ClipData
import android.content.ContentValues
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.core.content.FileProvider
import java.util.UUID
import java.io.ByteArrayOutputStream
import java.io.File
import java.net.URL
import javax.net.ssl.HttpsURLConnection

internal class SharedDownloadFiles(private val activity: Activity) {
    private val resolver = activity.contentResolver

    fun publish(path: String, title: String, artist: String, album: String,
                artwork: String, fallback: String, quality: String = "",
                qualityWarning: String = "", source: String = "",
                recordingVideoId: String = ""): Map<String, String>? {
        if (Build.VERSION.SDK_INT < 29) return null
        val file = File(path).canonicalFile
        val roots = listOfNotNull(activity.filesDir, activity.getExternalFilesDir(Environment.DIRECTORY_MUSIC))
        require(roots.any { file.path.startsWith(it.canonicalPath + File.separator) } && file.isFile)
        val mime = when (file.extension.lowercase()) {
            "aac" -> "audio/aac"
            "flac" -> "audio/flac"
            "m4a" -> "audio/mp4"
            "mp3" -> "audio/mpeg"
            "ogg", "opus" -> "audio/ogg"
            "wav" -> "audio/wav"
            "webm" -> "audio/webm"
            else -> "application/octet-stream"
        }
        val name = listOf(artist, title).filter(String::isNotBlank).joinToString(" - ")
            .replace(Regex("""[\p{Cntrl}\\/:*?"<>|]"""), "_").trim(' ', '.')
            .take(90).ifBlank { "SoulStream track" }
        val cover = readCover(artwork) ?: readCover(fallback)
        val audioUri = insert("$name.${file.extension}", mime) { output ->
            if (file.extension.lowercase() in setOf("aac", "mp3")) {
                output.write(id3(title, artist, album, cover))
            }
            file.inputStream().buffered().use { input ->
                if (file.extension.lowercase() in setOf("aac", "mp3")) {
                    stripOriginalId3(input)
                }
                input.copyTo(output)
            }
        }
        val result = mutableMapOf("audio" to audioUri.toString())
        if (cover != null) {
            runCatching {
                result["cover"] = writeCover(cover)
            }
        }
        if (file.extension.lowercase() !in setOf("aac", "mp3")) {
            runCatching {
                // Preserve downloaded lossless bytes and original embedded tags.
                // Export additional locally measured metadata in the sidecar.
                val tags = org.json.JSONObject(mapOf("title" to title, "artist" to artist, "album" to album))
                if (quality.isNotBlank()) tags.put("audioQuality", quality)
                if (qualityWarning.isNotBlank()) tags.put("qualityWarning", qualityWarning)
                if (source.isNotBlank()) tags.put("source", source)
                if (recordingVideoId.isNotBlank()) tags.put("recordingVideoId", recordingVideoId)
                val actual = resolver.query(audioUri, arrayOf(MediaStore.MediaColumns.DISPLAY_NAME),
                    null, null, null)?.use { if (it.moveToFirst()) it.getString(0) else null }
                val base = (actual ?: "$name.${file.extension}").substringBeforeLast(".")
                result["details"] = insert("$base.json", "application/json") {
                    it.write(tags.toString().toByteArray(Charsets.UTF_8))
                }.toString()
            }
        }
        return result
    }

    fun recoverCover(audio: String, artwork: String, fallback: String): String? {
        if (audio.startsWith("content://")) {
            if (Build.VERSION.SDK_INT < 29) return null
            downloadUri(audio)
        } else {
            // A private download can retain offline art without publishing
            // the audio. Accept only existing files in our download roots.
            val file = File(audio).canonicalFile
            val roots = listOfNotNull(activity.filesDir,
                activity.getExternalFilesDir(Environment.DIRECTORY_MUSIC))
                .map { File(it, "SoulStreamDownloads").canonicalFile }
            require(audio.startsWith("/") && file.isFile &&
                roots.any { file.parentFile == it })
        }
        val cover = readCover(artwork) ?: readCover(fallback) ?: return null
        return writeCover(cover)
    }

    private val coverDir get() = File(activity.filesDir, "download_covers")

    private fun writeCover(cover: ByteArray): String {
        val dir = coverDir
        check(dir.isDirectory || dir.mkdirs() || dir.isDirectory)
        val file = File(dir, "${UUID.randomUUID()}.jpg")
        try {
            file.outputStream().use { it.write(cover) }
            return Uri.fromFile(file).toString()
        } catch (error: Exception) {
            file.delete()
            throw error
        }
    }

    private fun privateCover(value: String): File? {
        val uri = Uri.parse(value)
        if (uri.scheme != "file") return null
        require(uri.authority.isNullOrEmpty())
        val file = File(requireNotNull(uri.path)).canonicalFile
        require(file.parentFile == coverDir.canonicalFile &&
            Regex("[0-9a-f-]{36}\\.jpg").matches(file.name))
        return file
    }

    @android.annotation.TargetApi(29)
    private fun insert(name: String, mime: String, write: (java.io.OutputStream) -> Unit): Uri {
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, mime)
            put(MediaStore.MediaColumns.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/SoulStream")
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = checkNotNull(resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values))
        try {
            checkNotNull(resolver.openOutputStream(uri)).buffered().use(write)
            val ready = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }
            check(resolver.update(uri, ready, null, null) > 0)
            return uri
        } catch (error: Exception) {
            runCatching { resolver.delete(uri, null, null) }
            throw error
        }
    }

    fun exists(value: String): Boolean = runCatching {
        resolver.openAssetFileDescriptor(downloadUri(value), "r")?.use { true } ?: false
    }.getOrDefault(false)

    fun delete(values: List<String>) {
        for (value in values) runCatching {
            val file = privateCover(value)
            if (file != null) file.delete()
            else resolver.delete(downloadUri(value), null, null)
        }
    }

    fun cover(value: String): ByteArray? =
        (privateCover(value)?.inputStream() ?: resolver.openInputStream(downloadUri(value)))
            ?.buffered()?.use { readLimited(it, 3 * 1024 * 1024) }

    fun share(values: List<String>, title: String) {
        val uris = ArrayList(values.map { value ->
            val file = privateCover(value)
            if (file == null) downloadUri(value)
            else FileProvider.getUriForFile(activity, "${activity.packageName}.downloadcovers", file)
        })
        val intent = Intent(if (uris.size > 1) Intent.ACTION_SEND_MULTIPLE else Intent.ACTION_SEND)
        intent.type = if (uris.size > 1) "*/*" else "audio/*"
        if (uris.size > 1) intent.putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
        else intent.putExtra(Intent.EXTRA_STREAM, uris.first())
        intent.clipData = ClipData.newUri(resolver, title, uris.first()).apply {
            uris.drop(1).forEach { addItem(ClipData.Item(it)) }
        }
        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        activity.startActivity(Intent.createChooser(intent, "Share download"))
    }

    private fun downloadUri(value: String): Uri = Uri.parse(value).also {
        require(it.scheme == "content" && it.authority == "media" &&
            it.pathSegments.size == 3 && it.pathSegments[1] == "downloads" &&
            it.lastPathSegment?.toLongOrNull() != null)
    }

    private fun readCover(value: String): ByteArray? = runCatching {
        val url = URL(value)
        require(url.protocol == "https" && url.userInfo == null)
        val connection = url.openConnection() as HttpsURLConnection
        connection.connectTimeout = 3500
        connection.readTimeout = 3500
        connection.instanceFollowRedirects = false
        val bytes = try {
            connection.inputStream.use { readLimited(it, 3 * 1024 * 1024) }
        } finally {
            connection.disconnect()
        }
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
        require(options.outWidth > 0 && options.outHeight > 0)
        options.inSampleSize = Integer.highestOneBit(
            maxOf(options.outWidth, options.outHeight).div(900).coerceAtLeast(1))
        options.inJustDecodeBounds = false
        val bitmap = checkNotNull(BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options))
        try {
            ByteArrayOutputStream().apply { bitmap.compress(Bitmap.CompressFormat.JPEG, 88, this) }.toByteArray()
        } finally {
            bitmap.recycle()
        }
    }.getOrNull()

    private fun readLimited(input: java.io.InputStream, limit: Int): ByteArray {
        val output = ByteArrayOutputStream()
        val buffer = ByteArray(8192)
        while (true) {
            val size = input.read(buffer)
            if (size < 0) break
            require(output.size() + size <= limit)
            output.write(buffer, 0, size)
        }
        return output.toByteArray()
    }

    private fun id3(title: String, artist: String, album: String, cover: ByteArray?): ByteArray {
        val frames = ByteArrayOutputStream()
        fun frame(id: String, bytes: ByteArray) {
            frames.write(id.toByteArray(Charsets.US_ASCII))
            frames.write(sizeBytes(bytes.size, 8))
            frames.write(byteArrayOf(0, 0))
            frames.write(bytes)
        }
        for ((id, value) in listOf("TIT2" to title, "TPE1" to artist, "TALB" to album)) {
            if (value.isNotBlank()) frame(id, byteArrayOf(1) + value.toByteArray(Charsets.UTF_16))
        }
        if (cover != null) {
            frame("APIC", byteArrayOf(0) + "image/jpeg".toByteArray(Charsets.US_ASCII) +
                byteArrayOf(0, 3, 0) + cover)
        }
        return byteArrayOf(73, 68, 51, 3, 0, 0) + sizeBytes(frames.size(), 7) + frames.toByteArray()
    }

    private fun sizeBytes(value: Int, bits: Int) =
        ByteArray(4) { ((value shr ((3 - it) * bits)) and ((1 shl bits) - 1)).toByte() }

    private fun stripOriginalId3(input: java.io.BufferedInputStream) {
        input.mark(10)
        val header = ByteArray(10)
        if (input.read(header) != 10 || !header.copyOfRange(0, 3).contentEquals(byteArrayOf(73, 68, 51))) {
            input.reset()
            return
        }
        var remaining = header.drop(6).fold(0) { size, byte -> (size shl 7) or (byte.toInt() and 127) }
        if (header[3].toInt() == 4 && (header[5].toInt() and 16) != 0) remaining += 10
        while (remaining > 0) {
            val skipped = input.skip(remaining.toLong()).toInt()
            check(skipped > 0)
            remaining -= skipped
        }
    }
}
