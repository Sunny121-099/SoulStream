package com.soulstream.app

import android.Manifest
import android.app.Activity
import android.app.KeyguardManager
import android.content.ComponentName
import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.database.ContentObserver
import android.media.audiofx.AudioEffect
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.MediaStore
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.KeyStore

class MainActivity : AudioServiceActivity() {
    private val channelName = "com.soulstream.app/local_audio"
    private val permissionRequestCode = 4109
    private val adminCredentialRequestCode = 4110
    private val playbackPulseRequestCode = 4111
    private val hummingRequestCode = 4112
    private var pendingScanResult: MethodChannel.Result? = null
    private var adminCredentialResult: MethodChannel.Result? = null
    private val updateDownloads by lazy { AppUpdateDownloads(this) }
    private val playbackPulse = PlaybackPulse()
    private var playbackPulsePermission: MethodChannel.Result? = null
    private var hummingPermission: MethodChannel.Result? = null
    private val hummingRecorder by lazy { HummingRecorder(applicationContext) }
    private var removeCallObserver: (() -> Unit)? = null
    private var removeVolumeObserver: (() -> Unit)? = null

    override fun onDestroy() {
        removeCallObserver?.invoke()
        removeVolumeObserver?.invoke()
        hummingRecorder.discard()
        playbackPulse.release()
        super.onDestroy()
    }

    override fun onStop() {
        hummingRecorder.discard()
        super.onStop()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        volumeControlStream = AudioManager.STREAM_MUSIC
        removeLegacyGeminiKey()
        enableHighRefreshRate()
    }

    private fun removeLegacyGeminiKey() {
        val alias = "soulstream.gemini"
        File(filesDir, ".auto-moods-key").delete()
        val prefs = getSharedPreferences(alias, MODE_PRIVATE)
        if (prefs.contains("key")) {
            runCatching {
                KeyStore.getInstance("AndroidKeyStore").apply { load(null) }.deleteEntry(alias)
            }
            prefs.edit().remove("key").apply()
        }
    }

    private fun enableHighRefreshRate() {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val currentDisplay = display ?: return
                val currentMode = currentDisplay.mode
                val bestMode = currentDisplay.supportedModes
                    .filter {
                        it.physicalWidth == currentMode.physicalWidth &&
                            it.physicalHeight == currentMode.physicalHeight
                    }
                    .maxByOrNull { it.refreshRate }
                if (bestMode != null && bestMode.modeId != currentMode.modeId) {
                    val params = window.attributes
                    params.preferredDisplayModeId = bestMode.modeId
                    window.attributes = params
                }
            }
        } catch (_: Exception) {
            // Keep default refresh rate if device blocks mode changes.
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {

        super.configureFlutterEngine(flutterEngine)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "com.soulstream.app/media_volume")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    onCancel(null)
                    val audio = getSystemService(AudioManager::class.java) ?: return
                    val handler = Handler(Looper.getMainLooper())
                    var previous: Pair<Int, Int>? = null
                    fun emitIfChanged() {
                        val stream = AudioManager.STREAM_MUSIC
                        val snapshot = audio.getStreamVolume(stream) to audio.getStreamMaxVolume(stream)
                        if (snapshot != previous) {
                            previous = snapshot
                            events.success(snapshot.first)
                        }
                    }
                    val observer = object : ContentObserver(handler) {
                        override fun onChange(selfChange: Boolean) = emitIfChanged()
                    }
                    val registered = runCatching {
                        contentResolver.registerContentObserver(Settings.System.CONTENT_URI, true, observer)
                    }.isSuccess
                    // Some Android builds change Bluetooth volume without notifying Settings.
                    val poll = object : Runnable {
                        override fun run() {
                            emitIfChanged()
                            handler.postDelayed(this, 350L)
                        }
                    }
                    removeVolumeObserver = {
                        handler.removeCallbacks(poll)
                        if (registered) contentResolver.unregisterContentObserver(observer)
                    }
                    poll.run()
                }

                override fun onCancel(arguments: Any?) {
                    removeVolumeObserver?.invoke()
                    removeVolumeObserver = null
                }
            })
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "com.soulstream.app/call_mode")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
                    removeCallObserver?.invoke()
                    val audio = getSystemService(AudioManager::class.java) ?: return
                    fun emit(mode: Int) {
                        events.success(mode == AudioManager.MODE_RINGTONE ||
                            mode == AudioManager.MODE_IN_CALL ||
                            mode == AudioManager.MODE_IN_COMMUNICATION)
                    }
                    val listener = AudioManager.OnModeChangedListener { emit(it) }
                    audio.addOnModeChangedListener(mainExecutor, listener)
                    removeCallObserver = { audio.removeOnModeChangedListener(listener) }
                    emit(audio.mode)
                }

                override fun onCancel(arguments: Any?) {
                    removeCallObserver?.invoke()
                    removeCallObserver = null
                }
            })
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.soulstream.app/app_icon")
            .setMethodCallHandler { call, result ->
                if (call.method == "setIcon") {
                    val alias = call.argument<String>("alias")
                    val allAliases = call.argument<List<String>>("allAliases").orEmpty()
                    if (alias.isNullOrEmpty()) {
                        result.error("invalid_alias", "Alias is required.", null)
                        return@setMethodCallHandler
                    }
                    packageManager.setComponentEnabledSetting(
                        ComponentName(packageName, packageName + alias),
                        PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                        PackageManager.DONT_KILL_APP
                    )
                    for (other in allAliases) {
                        if (other != alias) {
                            packageManager.setComponentEnabledSetting(
                                ComponentName(packageName, packageName + other),
                                PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                                PackageManager.DONT_KILL_APP
                            )
                        }
                    }
                    result.success(true)
                } else {
                    result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isOnWifi" -> {
                        try {
                            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
                            val network = cm.activeNetwork
                            val caps = cm.getNetworkCapabilities(network)
                            val onWifi = caps?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
                            result.success(onWifi)
                        } catch (_: Exception) {
                            result.success(true)
                        }
                    }
                    "getAppVersion" -> result.success(packageManager.getPackageInfo(packageName, 0).versionName)
                    "openGoogleSongSearch" -> result.success(openGoogleSongSearch())
                    "startHumming" -> {
                        val permission = Manifest.permission.RECORD_AUDIO
                        if (ContextCompat.checkSelfPermission(this, permission) == PackageManager.PERMISSION_GRANTED) {
                            result.success(runCatching { hummingRecorder.start() }.isSuccess)
                        } else if (hummingPermission == null) {
                            hummingPermission = result
                            ActivityCompat.requestPermissions(this, arrayOf(permission), hummingRequestCode)
                        } else {
                            result.success(false)
                        }
                    }
                    "finishHumming" -> result.success(runCatching { hummingRecorder.take() }.getOrNull())
                    "cancelHumming" -> {
                        hummingPermission?.success(false)
                        hummingPermission = null
                        hummingRecorder.discard()
                        result.success(null)
                    }
                    "getAppBuild" -> {
                        val info = packageManager.getPackageInfo(packageName, 0)
                        result.success(mapOf("name" to info.versionName,
                            "code" to androidx.core.content.pm.PackageInfoCompat.getLongVersionCode(info)))
                    }
                    "allowPlaybackPulse" -> {
                        val permission = Manifest.permission.RECORD_AUDIO
                        if (ContextCompat.checkSelfPermission(this, permission) == PackageManager.PERMISSION_GRANTED) {
                            result.success(true)
                        } else if (playbackPulsePermission == null) {
                            playbackPulsePermission = result
                            ActivityCompat.requestPermissions(this, arrayOf(permission), playbackPulseRequestCode)
                        } else {
                            result.success(false)
                        }
                    }
                    "playbackPulse" -> {
                        val level = runCatching { playbackPulse.read(call.argument<Int>("sessionId") ?: 0) }.getOrDefault(0.0)
                        result.success(level)
                    }
                    "startAppUpdate", "appUpdateStatus", "installAppUpdate" -> {
                        try {
                            when (call.method) {
                                "startAppUpdate" -> {
                                    updateDownloads.start(call.argument<String>("url").orEmpty())
                                    result.success(null)
                                }
                                "appUpdateStatus" -> result.success(updateDownloads.status())
                                else -> {
                                    updateDownloads.install()
                                    result.success(null)
                                }
                            }
                        } catch (_: Exception) {
                            result.error("app_update", "Could not complete the update action.", null)
                        }
                    }
                    "isLocalAdminAvailable" -> result.success(isLocalAdminAvailable())
                    "unlockLocalAdmin" -> unlockLocalAdmin(result)
                    "scanLocalAudio" -> handleScanLocalAudio(result)
                    "getPlaybackCacheDir" -> result.success(File(cacheDir, "playback").absolutePath)
                    "getDownloadsDir" -> {
                        val base = getExternalFilesDir(Environment.DIRECTORY_MUSIC) ?: filesDir
                        val dir = File(base, "SoulStreamDownloads")
                        if (!dir.exists()) dir.mkdirs()
                        result.success(dir.absolutePath)
                    }
                    "mediaOutput" -> {
                        val manager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                        val stream = AudioManager.STREAM_MUSIC
                        val max = manager.getStreamMaxVolume(stream).coerceAtLeast(1)
                        val level = call.argument<Int>("level")
                        if (level != null && !manager.isVolumeFixed) {
                            runCatching { manager.setStreamVolume(stream, level.coerceIn(0, max), 0) }
                        }
                        val route = runCatching {
                            if (Build.VERSION.SDK_INT >= 30) {
                                android.media.MediaRouter2.getInstance(this).systemController
                                    .selectedRoutes.firstOrNull()?.name?.toString()
                            } else null
                        }.getOrNull()
                        result.success(mapOf("route" to route, "max" to max,
                            "fixed" to manager.isVolumeFixed, "level" to manager.getStreamVolume(stream)))
                    }
                    "switchOutput" -> {
                        val shown = Build.VERSION.SDK_INT >= 34 && runCatching {
                            android.media.MediaRouter2.getInstance(this).showSystemOutputSwitcher()
                        }.getOrDefault(false)
                        if (!shown) runCatching {
                            startActivity(Intent(android.provider.Settings.ACTION_BLUETOOTH_SETTINGS))
                        }
                        result.success(null)
                    }
                    "shareTrack", "shareApp" -> {
                        val intent = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_TEXT, call.argument<String>("text"))
                        }
                        val title = if (call.method == "shareApp") "Share SoulStream" else "Share song"
                        runCatching { startActivity(Intent.createChooser(intent, title)) }
                            .onSuccess { result.success(null) }
                            .onFailure { result.error("share_unavailable", it.message, null) }
                    }
                    "getListeningDevice" -> {
                        val manager = getSystemService(AudioManager::class.java)
                        val attributes = AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_MEDIA).build()
                        val type = runCatching {
                            if (Build.VERSION.SDK_INT >= 33) {
                                manager?.getAudioDevicesForAttributes(attributes)?.firstOrNull()?.type
                            } else {
                                null
                            }
                        }.getOrNull()
                        val output = when (type) {
                            AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> "Phone speaker"
                            AudioDeviceInfo.TYPE_WIRED_HEADSET,
                            AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
                            AudioDeviceInfo.TYPE_USB_HEADSET -> "Wired headphones"
                            AudioDeviceInfo.TYPE_BLE_HEADSET -> "Bluetooth headset"
                            AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
                            AudioDeviceInfo.TYPE_BLE_SPEAKER -> "Bluetooth audio"
                            null -> "Unknown"
                            else -> "External audio"
                        }
                        val powerSaver = getSystemService(PowerManager::class.java)?.isPowerSaveMode ?: false
                        result.success(mapOf(
                            "output" to output,
                            "androidApi" to Build.VERSION.SDK_INT,
                            "powerSaver" to powerSaver
                        ))
                    }
                    "publishDownload", "recoverDownloadCover", "sharedDownloadExists", "readSharedCover", "deleteSharedDownload" -> {
                        Thread {
                            try {
                                val downloads = SharedDownloadFiles(this)
                                val value = when (call.method) {
                                    "publishDownload" -> downloads.publish(
                                        call.argument<String>("path").orEmpty(),
                                        call.argument<String>("title").orEmpty(),
                                        call.argument<String>("artist").orEmpty(),
                                        call.argument<String>("album").orEmpty(),
                                        call.argument<String>("artwork").orEmpty(),
                                        call.argument<String>("fallback").orEmpty()
                                    )
                                    "recoverDownloadCover" -> downloads.recoverCover(
                                        call.argument<String>("audio").orEmpty(),
                                        call.argument<String>("artwork").orEmpty(),
                                        call.argument<String>("fallback").orEmpty()
                                    )
                                    "sharedDownloadExists" ->
                                        downloads.exists(call.argument<String>("uri").orEmpty())
                                    "readSharedCover" ->
                                        downloads.cover(call.argument<String>("uri").orEmpty())
                                    else -> {
                                        downloads.delete(call.argument<List<String>>("uris").orEmpty())
                                        null
                                    }
                                }
                                runOnUiThread { result.success(value) }
                            } catch (_: Exception) {
                                runOnUiThread { result.error("shared_storage", "Could not access the download.", null) }
                            }
                        }.start()
                    }
                    "shareDownload" -> {
                        try {
                            SharedDownloadFiles(this).share(
                                call.argument<List<String>>("uris").orEmpty(),
                                call.argument<String>("title").orEmpty()
                            )
                            result.success(null)
                        } catch (_: Exception) {
                            result.error("share_download", "Could not open Android sharing.", null)
                        }
                    }
                    "openEqualizer" -> {
                        val sessionId = call.argument<Int>("audioSessionId") ?: 0
                        result.success(launchEqualizer(sessionId))
                    }
                    "getYouTubeMusicCookies" -> {
                        val manager = android.webkit.CookieManager.getInstance()
                        manager.flush()
                        result.success(manager.getCookie("https://music.youtube.com") ?: "")
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun openGoogleSongSearch(): Boolean {
        val google = "com.google.android.googlequicksearchbox"
        val actions = listOf(
            Intent("$google.MUSIC_SEARCH"),
            Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        )
        return actions.any { intent ->
            runCatching { startActivity(intent.setPackage(google)) }.isSuccess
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

    private fun isLocalAdminAvailable(): Boolean {
        val debugBuild = (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
        return debugBuild || BuildConfig.LOCAL_ADMIN_ENABLED
    }

    @Suppress("DEPRECATION")
    private fun unlockLocalAdmin(result: MethodChannel.Result) {
        if (!isLocalAdminAvailable() || adminCredentialResult != null) {
            result.success(false)
            return
        }
        val keyguard = getSystemService(KeyguardManager::class.java)
        if (keyguard == null || !keyguard.isDeviceSecure) {
            result.error("no_device_lock", "Set a screen lock in Android Settings.", null)
            return
        }
        val confirmation = keyguard.createConfirmDeviceCredentialIntent(
            "SoulStream Admin", "Unlock with your device credentials"
        )
        if (confirmation == null) {
            result.success(false)
            return
        }
        adminCredentialResult = result
        try {
            startActivityForResult(confirmation, adminCredentialRequestCode)
        } catch (_: Exception) {
            adminCredentialResult = null
            result.success(false)
        }
    }

    @Deprecated("Uses Android's system credential confirmation.")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == adminCredentialRequestCode) {
            val result = adminCredentialResult
            adminCredentialResult = null
            result?.success(resultCode == Activity.RESULT_OK)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == hummingRequestCode) {
            val pending = hummingPermission
            hummingPermission = null
            if (pending != null) {
                val granted = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
                pending.success(granted && runCatching { hummingRecorder.start() }.isSuccess)
            }
        }
        if (requestCode == playbackPulseRequestCode) {
            playbackPulsePermission?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            playbackPulsePermission = null
        }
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
