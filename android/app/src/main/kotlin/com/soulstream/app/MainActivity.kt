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
import android.media.audiofx.AudioEffect
import android.media.audiofx.Equalizer
import android.media.audiofx.LoudnessEnhancer
import android.media.audiofx.Virtualizer
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.PowerManager
import android.provider.MediaStore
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
    private var eqEffect: Equalizer? = null
    private var loudnessEffect: LoudnessEnhancer? = null
    private var virtualizerEffect: Virtualizer? = null
    private var attachedSessionId: Int = 0

    override fun onDestroy() {
        removeCallObserver?.invoke()
        hummingRecorder.discard()
        playbackPulse.release()
        releaseAudioEffects()
        super.onDestroy()
    }

    private fun releaseAudioEffects() {
        runCatching { eqEffect?.release() }
        runCatching { loudnessEffect?.release() }
        runCatching { virtualizerEffect?.release() }
        eqEffect = null
        loudnessEffect = null
        virtualizerEffect = null
        attachedSessionId = 0
    }

    override fun onStop() {
        hummingRecorder.discard()
        super.onStop()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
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

    private fun getOutputRouteInfo(): Map<String, Any> {
        val manager = getSystemService(AudioManager::class.java)
        val devices = runCatching {
            manager?.getDevices(AudioManager.GET_DEVICES_OUTPUTS)?.toList().orEmpty()
        }.getOrDefault(emptyList())

        val externalDevice = devices.firstOrNull { device ->
            when (device.type) {
                AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
                AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
                AudioDeviceInfo.TYPE_BLE_HEADSET,
                AudioDeviceInfo.TYPE_BLE_SPEAKER,
                AudioDeviceInfo.TYPE_BLE_BROADCAST,
                AudioDeviceInfo.TYPE_WIRED_HEADSET,
                AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
                AudioDeviceInfo.TYPE_USB_DEVICE,
                AudioDeviceInfo.TYPE_USB_ACCESSORY,
                AudioDeviceInfo.TYPE_USB_HEADSET,
                AudioDeviceInfo.TYPE_HEARING_AID -> true
                else -> false
            }
        }

        if (externalDevice != null) {
            val routeType = when (externalDevice.type) {
                AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
                AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
                AudioDeviceInfo.TYPE_BLE_HEADSET,
                AudioDeviceInfo.TYPE_BLE_SPEAKER,
                AudioDeviceInfo.TYPE_BLE_BROADCAST -> "bluetooth"
                AudioDeviceInfo.TYPE_WIRED_HEADSET,
                AudioDeviceInfo.TYPE_WIRED_HEADPHONES -> "wired"
                AudioDeviceInfo.TYPE_USB_DEVICE,
                AudioDeviceInfo.TYPE_USB_ACCESSORY,
                AudioDeviceInfo.TYPE_USB_HEADSET -> "usb"
                AudioDeviceInfo.TYPE_HEARING_AID -> "hearing_aid"
                else -> "external"
            }
            val fallbackName = when (routeType) {
                "bluetooth" -> "Bluetooth Audio"
                "wired" -> "Wired Headphones"
                "usb" -> "USB Audio"
                else -> "External Audio"
            }
            val productName = externalDevice.productName?.toString()?.trim().orEmpty()
            val deviceName = if (productName.isNotEmpty()) productName else fallbackName
            return mapOf(
                "isPhoneSpeaker" to false,
                "deviceName" to deviceName,
                "routeType" to routeType
            )
        }

        return mapOf(
            "isPhoneSpeaker" to true,
            "deviceName" to "Phone Speaker",
            "routeType" to "speaker"
        )
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
                    "getAudioOutputInfo" -> result.success(getOutputRouteInfo())
                    "attachAudioEffects" -> {
                        val sessionId = call.argument<Int>("audioSessionId") ?: 0
                        if (sessionId > 0 && sessionId != attachedSessionId) {
                            releaseAudioEffects()
                            attachedSessionId = sessionId
                            try {
                                eqEffect = Equalizer(0, sessionId)
                            } catch (_: Exception) {
                                eqEffect = null
                            }
                            try {
                                loudnessEffect = LoudnessEnhancer(sessionId)
                            } catch (_: Exception) {
                                loudnessEffect = null
                            }
                            try {
                                virtualizerEffect = Virtualizer(0, sessionId)
                            } catch (_: Exception) {
                                virtualizerEffect = null
                            }
                        }
                        val eq = eqEffect
                        val bandCount = runCatching { eq?.numberOfBands?.toInt() }.getOrNull() ?: 0
                        val range = runCatching { eq?.bandLevelRange }.getOrNull()
                        val minLevelMb = range?.getOrNull(0)?.toInt() ?: -1500
                        val maxLevelMb = range?.getOrNull(1)?.toInt() ?: 1500
                        val centerFreqsHz = if (eq != null && bandCount > 0) {
                            (0 until bandCount).map { i ->
                                runCatching { eq.getCenterFreq(i.toShort()) / 1000 }.getOrDefault(0)
                            }
                        } else {
                            emptyList()
                        }
                        val response = mutableMapOf<String, Any>(
                            "supported" to (eq != null),
                            "bandCount" to bandCount,
                            "minLevelMb" to minLevelMb,
                            "maxLevelMb" to maxLevelMb,
                            "centerFreqsHz" to centerFreqsHz,
                            "loudnessSupported" to (loudnessEffect != null),
                            "spatialSupported" to (virtualizerEffect != null)
                        )
                        response.putAll(getOutputRouteInfo())
                        result.success(response)
                    }
                    "setEqConfig" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        val bandLevelsMb = call.argument<List<Int>>("bandLevelsMb")
                        val eq = eqEffect
                        val applied = if (eq != null) {
                            runCatching {
                                val range = eq.bandLevelRange
                                val minMb = range.getOrNull(0)?.toInt() ?: -1500
                                val maxMb = range.getOrNull(1)?.toInt() ?: 1500
                                if (bandLevelsMb != null) {
                                    val count = minOf(bandLevelsMb.size, eq.numberOfBands.toInt())
                                    for (i in 0 until count) {
                                        val clamped = bandLevelsMb[i].coerceIn(minMb, maxMb)
                                        eq.setBandLevel(i.toShort(), clamped.toShort())
                                    }
                                }
                                eq.enabled = enabled
                                true
                            }.getOrDefault(false)
                        } else {
                            false
                        }
                        result.success(applied)
                    }
                    "setLoudnessNormalization" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        val disableOnSpeaker = call.argument<Boolean>("disableOnSpeaker") ?: true
                        val isPhoneSpeaker = getOutputRouteInfo()["isPhoneSpeaker"] as Boolean
                        val active = enabled && !(disableOnSpeaker && isPhoneSpeaker)
                        runCatching {
                            loudnessEffect?.setTargetGain(if (active) 300 else 0)
                            loudnessEffect?.enabled = active
                        }
                        result.success(mapOf(
                            "active" to active,
                            "isPhoneSpeaker" to isPhoneSpeaker,
                            "supported" to (loudnessEffect != null)
                        ))
                    }
                    "setSpatialAudio" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        runCatching {
                            virtualizerEffect?.setStrength(if (enabled) 700.toShort() else 0.toShort())
                            virtualizerEffect?.enabled = enabled
                        }
                        result.success(mapOf(
                            "active" to (enabled && virtualizerEffect != null),
                            "supported" to (virtualizerEffect != null)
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

    @Suppress("DEPRECATION")
    private fun queryLocalAudio(): List<Map<String, Any>> {
        val songs = mutableListOf<Map<String, Any>>()
        val projectionList = mutableListOf(
            MediaStore.Audio.Media._ID,
            MediaStore.Audio.Media.TITLE,
            MediaStore.Audio.Media.ARTIST,
            MediaStore.Audio.Media.ALBUM,
            MediaStore.Audio.Media.DURATION,
            MediaStore.Audio.Media.ALBUM_ID,
            MediaStore.Audio.Media.DATA
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            projectionList.add(MediaStore.Audio.Media.RELATIVE_PATH)
        }
        val projection = projectionList.toTypedArray()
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
            val dataCol = cursor.getColumnIndex(MediaStore.Audio.Media.DATA)
            val relPathCol = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                cursor.getColumnIndex(MediaStore.Audio.Media.RELATIVE_PATH)
            } else {
                -1
            }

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

                val rawDataPath = if (dataCol >= 0) cursor.getString(dataCol) else null
                val rawRelPath = if (relPathCol >= 0) cursor.getString(relPathCol) else null
                val folderPath = when {
                    !rawDataPath.isNullOrBlank() -> File(rawDataPath).parent ?: ""
                    !rawRelPath.isNullOrBlank() -> rawRelPath.trimEnd('/')
                    else -> ""
                }

                songs.add(
                    mapOf(
                        "id" to "local_$id",
                        "title" to (cursor.getString(titleCol) ?: "Unknown Track"),
                        "artist" to (cursor.getString(artistCol) ?: "Unknown Artist"),
                        "album" to (cursor.getString(albumCol) ?: "Device Music"),
                        "durationMs" to durationMs,
                        "audioUrl" to contentUri,
                        "imageUrl" to artUri,
                        "folderPath" to folderPath
                    )
                )
            }
        }
        return songs
    }
}
