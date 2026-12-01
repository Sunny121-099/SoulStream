package com.soulstream.app

import android.Manifest
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import android.content.ContentUris
import android.content.Intent
import android.content.pm.PackageManager
import android.media.audiofx.AudioEffect
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : AudioServiceActivity() {
    private val channelName = "com.soulstream.app/local_audio"
    private val permissionRequestCode = 4109
    private var pendingScanResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "extractWithNewPipe" -> {
                        val videoId = call.argument<String>("videoId").orEmpty()
                        CoroutineScope(Dispatchers.IO).launch {
                            try {
                                val extracted = YouTubeExtractionEngines.extractWithNewPipe(videoId)
                                runOnUiThread { result.success(extracted) }
                            } catch (error: Exception) {
                                runOnUiThread { result.error("NEWPIPE_EXTRACTION_FAILED", error.message ?: "NewPipe extraction failed", null) }
                            }
                        }
                    }
                    "extractWithInnerTube" -> {
                        val videoId = call.argument<String>("videoId").orEmpty()
                        CoroutineScope(Dispatchers.Main).launch {
                            try {
                                val extracted = YouTubeExtractionEngines.extractWithInnerTube(videoId)
                                runOnUiThread { result.success(extracted) }
                            } catch (error: Exception) {
                                runOnUiThread { result.error("INNERTUBEX_EXTRACTION_FAILED", error.message ?: "InnerTubeX extraction failed", null) }
                            }
                        }
                    }
                    "scanLocalAudio" -> handleScanLocalAudio(result)
                    "getDownloadsDir" -> {
                        val base = getExternalFilesDir(Environment.DIRECTORY_MUSIC) ?: filesDir
                        val dir = File(base, "SoulStreamDownloads")
                        if (!dir.exists()) dir.mkdirs()
                        result.success(dir.absolutePath)
                    }
                    "openEqualizer" -> {
                        val sessionId = call.argument<Int>("audioSessionId") ?: 0
                        result.success(launchEqualizer(sessionId))
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun launchEqualizer(audioSessionId: Int): Boolean {
        return try {
            val intent = Intent(AudioEffect.ACTION_DISPLAY_AUDIO_EFFECT_CONTROL_PANEL).apply {
                putExtra(AudioEffect.EXTRA_AUDIO_SESSION, audioSessionId)
                putExtra(AudioEffect.EXTRA_PACKAGE_NAME, packageName)
                putExtra(AudioEffect.EXTRA_CONTENT_TYPE, AudioEffect.CONTENT_TYPE_MUSIC)
            }
            if (intent.resolveActivity(packageManager) != null) {
                startActivityForResult(intent, 0)
                true
            } else {
                false
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun requiredAudioPermission(): String {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            Manifest.permission.READ_MEDIA_AUDIO
        } else {
            Manifest.permission.READ_EXTERNAL_STORAGE
        }
    }

    private fun handleScanLocalAudio(result: MethodChannel.Result) {
        val permission = requiredAudioPermission()
        val granted = ContextCompat.checkSelfPermission(this, permission) ==
            PackageManager.PERMISSION_GRANTED
        if (granted) {
            result.success(queryLocalAudio())
        } else {
            pendingScanResult = result
            ActivityCompat.requestPermissions(this, arrayOf(permission), permissionRequestCode)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == permissionRequestCode) {
            val result = pendingScanResult
            pendingScanResult = null
            if (result != null) {
                val granted = grantResults.isNotEmpty() &&
                    grantResults[0] == PackageManager.PERMISSION_GRANTED
                if (granted) {
                    result.success(queryLocalAudio())
                } else {
                    result.error("PERMISSION_DENIED", "Audio storage permission denied.", null)
                }
            }
        }
    }

    private fun queryLocalAudio(): List<Map<String, Any>> {
        val songs = mutableListOf<Map<String, Any>>()
        val projection = arrayOf(
            MediaStore.Audio.Media._ID,
            MediaStore.Audio.Media.TITLE,
            MediaStore.Audio.Media.ARTIST,
            MediaStore.Audio.Media.ALBUM,
            MediaStore.Audio.Media.DURATION,
            MediaStore.Audio.Media.ALBUM_ID
        )
        val selection = "${MediaStore.Audio.Media.IS_MUSIC} != 0"
        val sortOrder = "${MediaStore.Audio.Media.TITLE} ASC"

        contentResolver.query(
            MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
            projection,
            selection,
            null,
            sortOrder
        )?.use { cursor ->
            val idCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
            val titleCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.TITLE)
            val artistCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ARTIST)
            val albumCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM)
            val durationCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DURATION)
            val albumIdCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM_ID)

            while (cursor.moveToNext() && songs.size < 250) {
                val id = cursor.getLong(idCol)
                val durationMs = cursor.getLong(durationCol)
                if (durationMs < 5000L) continue

                val contentUri = ContentUris.withAppendedId(
                    MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                    id
                ).toString()

                val albumId = cursor.getLong(albumIdCol)
                val artUri = ContentUris.withAppendedId(
                    Uri.parse("content://media/external/audio/albumart"),
                    albumId
                ).toString()

                songs.add(
                    mapOf(
                        "id" to "local_$id",
                        "title" to (cursor.getString(titleCol) ?: "Unknown Track"),
                        "artist" to (cursor.getString(artistCol) ?: "Unknown Artist"),
                        "album" to (cursor.getString(albumCol) ?: "Device Music"),
                        "durationMs" to durationMs,
                        "audioUrl" to contentUri,
                        "imageUrl" to artUri
                    )
                )
            }
        }
        return songs
    }
}
