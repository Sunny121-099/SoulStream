package com.soulstream.app

import com.soulstream.audio.SoulRenderers
import android.Manifest
import android.app.Activity
import android.app.KeyguardManager
import android.app.NotificationManager
import android.content.ComponentName
import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.database.ContentObserver
import android.media.AudioAttributes
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.Ringtone
import android.media.RingtoneManager
import android.media.AudioMixerAttributes
import android.media.MediaCodecList
import android.media.audiofx.AudioEffect
import android.media.audiofx.DynamicsProcessing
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
import android.view.KeyEvent
import android.webkit.CookieManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.KeyStore
import kotlin.math.log10

class MainActivity : AudioServiceActivity() {
    private val channelName = "com.soulstream.app/local_audio"
    private var lyricsTranslationBridge: LyricsTranslationBridge? = null
    private val soulmateToneHandler = Handler(Looper.getMainLooper())
    private var soulmateTone: Ringtone? = null

    private fun stopSoulmateTone() {
        soulmateToneHandler.removeCallbacksAndMessages(null)
        runCatching { soulmateTone?.stop() }
        soulmateTone = null
    }

    private fun playSoulmateApprovalTone() {
        if (!activityResumed || (packageName != "com.soulstream.app.preview.analytics" && !(BuildConfig.OFFICIAL_RELEASE_ENABLED && packageName == "com.soulstream.app"))) return
        runCatching {
            val audio = getSystemService(AudioManager::class.java) ?: return
            val notifications = getSystemService(NotificationManager::class.java) ?: return
            if (audio.ringerMode != AudioManager.RINGER_MODE_NORMAL ||
                audio.getStreamVolume(AudioManager.STREAM_NOTIFICATION) == 0 ||
                notifications.currentInterruptionFilter != NotificationManager.INTERRUPTION_FILTER_ALL) return
            val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION) ?: return
            stopSoulmateTone()
            val tone = RingtoneManager.getRingtone(this, uri) ?: return
            tone.audioAttributes = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()
            soulmateTone = tone
            tone.play()
            soulmateToneHandler.postDelayed({ stopSoulmateTone() }, 1500L)
        }
    }

    private var sharedTrackChannel: MethodChannel? = null
    private var pendingSharedTrack: String? = null

    private fun captureSharedTrack(incoming: Intent?) {
        if (incoming?.action != Intent.ACTION_VIEW) return
        val uri = incoming.data ?: return
        if (!uri.isHierarchical || uri.userInfo != null || uri.fragment != null) return
        val native = uri.scheme == "soulstream" && uri.host == "song" &&
            uri.port == -1 && (uri.path.isNullOrEmpty() || uri.path == "/")
        val web = uri.scheme == "https" &&
            (uri.host == "sunny121-099.github.io" || uri.host == "craftedbysunny.github.io") &&
            (uri.port == -1 || uri.port == 443) && uri.encodedPath == BuildConfig.SHARED_LINK_PATH
        if (!native && !web) return
        val ids = uri.getQueryParameters("v")
        if (ids.size != 1 || !ids.single().matches(Regex("^[A-Za-z0-9_-]{11}$"))) return
        pendingSharedTrack = ids.single()
        // Consume the external URI rather than re-opening on Activity recreation.
        incoming.data = null
        sharedTrackChannel?.invokeMethod("sharedTrackPending", null)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureSharedTrack(intent)
    }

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
    private var emitMediaVolume: (() -> Unit)? = null
    private var activityResumed = false
    private var fullPlayerVolumeKeysRequested = false
    private val ownedVolumeDown = mutableMapOf<Int, Long>()

    override fun onResume() {
        super.onResume()
        activityResumed = true
    }

    override fun onPause() {
        activityResumed = false
        stopSoulmateTone()
        super.onPause()
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val direction = when (event.keyCode) {
            KeyEvent.KEYCODE_VOLUME_UP -> 1
            KeyEvent.KEYCODE_VOLUME_DOWN -> -1
            else -> return super.dispatchKeyEvent(event)
        }
        if (event.action == KeyEvent.ACTION_UP) {
            if (ownedVolumeDown.remove(event.keyCode) == event.downTime) return true
            return super.dispatchKeyEvent(event)
        }
        if (event.action != KeyEvent.ACTION_DOWN) return super.dispatchKeyEvent(event)

        if (event.repeatCount != 0) {
            if (ownedVolumeDown[event.keyCode] != event.downTime) {
                return super.dispatchKeyEvent(event)
            }
            // Never hand an already-owned gesture to a second handler.
            if (!event.isCanceled) changeFullPlayerVolume(direction)
            return true
        }

        ownedVolumeDown.remove(event.keyCode)
        if (event.isCanceled || !event.hasNoModifiers() ||
            !changeFullPlayerVolume(direction)) {
            return super.dispatchKeyEvent(event)
        }
        ownedVolumeDown[event.keyCode] = event.downTime
        return true
    }

    private fun changeFullPlayerVolume(direction: Int): Boolean {
        if (!fullPlayerVolumeKeysRequested || !activityResumed || !hasWindowFocus() ||
            Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return false
        val audio = getSystemService(AudioManager::class.java) ?: return false
        val accepted = runCatching {
            val stream = AudioManager.STREAM_MUSIC
            if (audio.mode != AudioManager.MODE_NORMAL || audio.isVolumeFixed ||
                audio.isStreamMute(stream)) return@runCatching false
            val routes = android.media.MediaRouter2.getInstance(this)
                .systemController.selectedRoutes
            if (routes.isEmpty() || routes.any { !it.isSystemRoute }) {
                return@runCatching false
            }
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                .build()
            val devices = audio.getAudioDevicesForAttributes(attrs)
            val device = devices.singleOrNull() ?: return@runCatching false
            if (device.type != AudioDeviceInfo.TYPE_BUILTIN_SPEAKER &&
                device.type != AudioDeviceInfo.TYPE_WIRED_HEADPHONES &&
                device.type != AudioDeviceInfo.TYPE_WIRED_HEADSET) return@runCatching false

            val current = audio.getStreamVolume(stream)
            val low = audio.getStreamMinVolume(stream)
            val high = audio.getStreamMaxVolume(stream)
            if (low >= high || current !in low..high) return@runCatching false
            val next = (current + direction).coerceIn(low, high)
            if (next != current) {
                // Reuse the existing media slider's public native route, with
                // no request to show UI or alter ringer/DND policy.
                audio.setStreamVolume(stream, next, 0)
            }
            true
        }.getOrDefault(false)
        if (accepted) runCatching { emitMediaVolume?.invoke() }
        return accepted
    }
    private var dynamicsProcessing: DynamicsProcessing? = null
    private var attachedDspSessionId: Int = 0
    private var bitPerfectUsbDevice: AudioDeviceInfo? = null
    private var audioDeviceCallback: AudioDeviceCallback? = null
    private var verifiedBitPerfectSampleRateHz: Int? = null
    private var verifiedBitPerfectEncoding: String? = null

    override fun onDestroy() {
        lyricsTranslationBridge?.dispose()
        lyricsTranslationBridge = null
        stopSoulmateTone()
        sharedTrackChannel?.setMethodCallHandler(null)
        sharedTrackChannel = null
        removeCallObserver?.invoke()
        removeVolumeObserver?.invoke()
        audioDeviceCallback?.let { cb ->
            getSystemService(AudioManager::class.java)?.unregisterAudioDeviceCallback(cb)
        }
        audioDeviceCallback = null
        clearBitPerfectMixer()
        runCatching { dynamicsProcessing?.release() }
        dynamicsProcessing = null
        attachedDspSessionId = 0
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
        captureSharedTrack(intent)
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
        lyricsTranslationBridge?.dispose()
        lyricsTranslationBridge = LyricsTranslationBridge(flutterEngine.dartExecutor.binaryMessenger)
        sharedTrackChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger, "com.soulstream.app/shared_track"
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method == "takePendingSharedTrack") {
                    val track = pendingSharedTrack
                    pendingSharedTrack = null
                    result.success(track)
                } else result.notImplemented()
            }
        }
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
                    emitMediaVolume = ::emitIfChanged
                    // Some Android builds change Bluetooth volume without notifying Settings.
                    val poll = object : Runnable {
                        override fun run() {
                            emitIfChanged()
                            handler.postDelayed(this, 350L)
                        }
                    }
                    val deviceObserver = object : AudioDeviceCallback() {
                        private fun refreshRoute() {
                            previous = null
                            emitIfChanged()
                        }
                        override fun onAudioDevicesAdded(devices: Array<out AudioDeviceInfo>?) = refreshRoute()
                        override fun onAudioDevicesRemoved(devices: Array<out AudioDeviceInfo>?) = refreshRoute()
                    }
                    val observingDevices = runCatching {
                        audio.registerAudioDeviceCallback(deviceObserver, handler)
                    }.isSuccess
                    removeVolumeObserver = {
                        if (observingDevices) audio.unregisterAudioDeviceCallback(deviceObserver)
                        handler.removeCallbacks(poll)
                        if (registered) contentResolver.unregisterContentObserver(observer)
                    }
                    poll.run()
                }

                override fun onCancel(arguments: Any?) {
                    emitMediaVolume = null
                    removeVolumeObserver?.invoke()
                    removeVolumeObserver = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.soulstream/spotify_cookie")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getSpDcCookie" -> {
                        try {
                            val cookieManager = CookieManager.getInstance()
                            cookieManager.flush()
                            val urls = listOf(
                                "https://open.spotify.com",
                                "https://spotify.com",
                                "https://accounts.spotify.com"
                            )
                            var found: String? = null
                            for (url in urls) {
                                val cookieStr = cookieManager.getCookie(url) ?: continue
                                for (part in cookieStr.split(";")) {
                                    val trimmed = part.trim()
                                    if (trimmed.startsWith("sp_dc=")) {
                                        val value = trimmed.substring("sp_dc=".length).trim()
                                        if (value.isNotEmpty()) {
                                            found = value
                                            break
                                        }
                                    }
                                }
                                if (found != null) break
                            }
                            result.success(found)
                        } catch (e: Exception) {
                            result.error("COOKIE_ERROR", e.message, null)
                        }
                    }
                    "clearSpotifyCookies" -> {
                        try {
                            val cookieManager = CookieManager.getInstance()
                            cookieManager.removeAllCookies {
                                cookieManager.flush()
                                result.success(true)
                            }
                        } catch (e: Exception) {
                            result.error("COOKIE_ERROR", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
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
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "com.soulstream.app/audio_route")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    onCancel(null)
                    val audio = getSystemService(AudioManager::class.java) ?: return
                    val handler = Handler(Looper.getMainLooper())
                    val callback = object : AudioDeviceCallback() {
                        override fun onAudioDevicesAdded(addedDevices: Array<out AudioDeviceInfo>?) {
                            events.success(buildAudioCapabilities(preferUsbDac = false))
                        }

                        override fun onAudioDevicesRemoved(removedDevices: Array<out AudioDeviceInfo>?) {
                            val tracked = bitPerfectUsbDevice
                            if (tracked != null && removedDevices?.any { it.id == tracked.id } == true) {
                                clearBitPerfectMixer()
                            }
                            events.success(buildAudioCapabilities(preferUsbDac = false))
                        }
                    }
                    audioDeviceCallback = callback
                    audio.registerAudioDeviceCallback(callback, handler)
                    events.success(buildAudioCapabilities(preferUsbDac = false))
                }

                override fun onCancel(arguments: Any?) {
                    audioDeviceCallback?.let { cb ->
                        getSystemService(AudioManager::class.java)?.unregisterAudioDeviceCallback(cb)
                    }
                    audioDeviceCallback = null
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
                    "playSoulmateApprovalTone" -> { playSoulmateApprovalTone(); result.success(null) }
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
                            "code" to androidx.core.content.pm.PackageInfoCompat.getLongVersionCode(info),
                            "package" to packageName))
                    }
                    "getSoulmatePhoneModel" -> result.success(Build.MODEL)
                    "getAnalyticsDeviceProfile" -> {
                        // Dart calls this only for an active, consented analytics session.
                        // No hardware identifiers, device names, advertising IDs or location.
                        if ((packageName != "com.soulstream.app.preview.analytics" && !(BuildConfig.OFFICIAL_RELEASE_ENABLED && packageName == "com.soulstream.app"))) {
                            result.success(null)
                        } else {
                        val info = packageManager.getPackageInfo(packageName, 0)
                        result.success(mapOf(
                            "manufacturer" to Build.MANUFACTURER,
                            "model" to Build.MODEL,
                            "sdk" to Build.VERSION.SDK_INT,
                            "version" to info.versionName,
                            "build" to androidx.core.content.pm.PackageInfoCompat.getLongVersionCode(info)
                        ))
                        }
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
                    "scanLocalAudio" -> {
                        if (call.argument<Boolean>("localMusic") == true) {
                            handleScanLocalAudio(result, call.argument<Boolean>("requestAgain") == true)
                        } else {
                            result.error("PERMISSION_DENIED", "Open Local Music to scan songs.", null)
                        }
                    }
                    "getPlaybackCacheDir" -> result.success(File(cacheDir, "playback").absolutePath)
                    "getDownloadsDir" -> {
                        // App-only new downloads must stay outside the shared
                        // media index, even on Android versions before scoped storage.
                        val base = if (call.argument<Boolean>("appOnly") != false) filesDir
                            else getExternalFilesDir(Environment.DIRECTORY_MUSIC) ?: filesDir
                        val dir = File(base, "SoulStreamDownloads")
                        if (!dir.exists()) dir.mkdirs()
                        result.success(dir.absolutePath)
                    }
                    "setFullPlayerVolumeKeys" -> {
                        fullPlayerVolumeKeysRequested = call.argument<Boolean>("enabled") == true
                        result.success(null)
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
                    "shareTrack" -> {
                        val intent = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_TEXT, call.argument<String>("text"))
                        }
                        startActivity(Intent.createChooser(intent, "Share song"))
                        result.success(null)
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
                    "configureOutput", "upgradeCapability", "prepareUpgrade", "upgradeStatus", "cancelUpgrade",
                    "higherLossyCapability", "prepareHigherLossy", "higherLossyStatus", "cancelHigherLossy" -> {
                        try {
                            val args = call.arguments<Map<String, Any>>() ?: emptyMap()
                            result.success(SoulRenderers.command(call.method,
                                call.argument<Int>("session") ?: 0, args))
                        } catch (e: Exception) {
                            result.error("audio_output", "Android could not apply this audio change", null)
                        }
                    }
                    "getAudioCapabilities" -> {
                        val preferUsbDac = call.argument<Boolean>("preferUsbDac") ?: false
                        result.success(buildAudioCapabilities(preferUsbDac))
                    }
                    "setBitPerfectOutput" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        val sampleRateHz = call.argument<Int>("sampleRateHz")
                        val encoding = call.argument<String>("encoding")
                        result.success(setBitPerfectOutput(enabled, sampleRateHz, encoding))
                    }
                    "applySevenBandDsp" -> {
                        val audioSessionId = call.argument<Int>("audioSessionId") ?: 0
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        val bandGainsDb = call.argument<List<Number>>("bandGainsDb")
                            ?.map { it.toDouble() }
                            .orEmpty()
                        val balance = call.argument<Number>("balance")?.toDouble() ?: 0.0
                        val loudnessGainDb = call.argument<Number>("loudnessGainDb")?.toDouble() ?: 0.0
                        val suspendAll = call.argument<Boolean>("suspendAll") ?: false
                        result.success(
                            applySevenBandDsp(
                                audioSessionId = audioSessionId,
                                enabled = enabled,
                                bandGainsDb = bandGainsDb,
                                balance = balance,
                                loudnessGainDb = loudnessGainDb,
                                suspendAll = suspendAll
                            )
                        )
                    }
                    "setSpatialAudio" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        result.success(setSpatialAudio(enabled, call.argument<Int>("channels") ?: 0,
                            call.argument<Int>("sampleRate") ?: 0))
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
                                        call.argument<String>("fallback").orEmpty(),
                                        call.argument<String>("quality").orEmpty(),
                                        call.argument<String>("qualityWarning").orEmpty(),
                                        call.argument<String>("source").orEmpty(),
                                        call.argument<String>("recordingVideoId").orEmpty()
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
                    "getYouTubePlaybackCookies" -> {
                        val host = call.argument<String>("host")
                        if (host == "s.youtube.com" || host == "music.youtube.com") {
                            val manager = android.webkit.CookieManager.getInstance()
                            result.success(manager.getCookie("https://$host/api/stats/playback") ?: "")
                        } else {
                            result.success("")
                        }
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

    private fun buildAudioCapabilities(preferUsbDac: Boolean): Map<String, Any?> {
        val audioManager = getSystemService(AudioManager::class.java)
        val outputs = audioManager?.getDevices(AudioManager.GET_DEVICES_OUTPUTS).orEmpty()
        val usbDevice = outputs.firstOrNull {
            it.type == AudioDeviceInfo.TYPE_USB_DEVICE || it.type == AudioDeviceInfo.TYPE_USB_HEADSET
        }
        val btDevice = outputs.firstOrNull {
            it.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
                it.type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                it.type == AudioDeviceInfo.TYPE_BLE_SPEAKER
        }
        val wiredDevice = outputs.firstOrNull {
            it.type == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
                it.type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES
        }
        val speakerDevice = outputs.firstOrNull {
            it.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER
        }
        val routedDevice = runCatching {
            if (Build.VERSION.SDK_INT >= 33 && audioManager != null) {
                val attrs = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .build()
                audioManager.getAudioDevicesForAttributes(attrs).firstOrNull()
            } else {
                null
            }
        }.getOrNull()

        // A connected device or a user's preference is not proof of routing.
        val activeDevice = routedDevice ?: outputs.singleOrNull()
            ?: if (usbDevice == null && btDevice == null && wiredDevice == null) speakerDevice else null

        val isUsbDac = activeDevice != null && (
            activeDevice.type == AudioDeviceInfo.TYPE_USB_DEVICE ||
                activeDevice.type == AudioDeviceInfo.TYPE_USB_HEADSET
            )
        val isPhoneSpeaker = activeDevice?.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER
        val routeType = when {
            isUsbDac -> "usb_dac"
            activeDevice?.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
                activeDevice?.type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                activeDevice?.type == AudioDeviceInfo.TYPE_BLE_SPEAKER -> "bluetooth"
            activeDevice?.type == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
                activeDevice?.type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES -> "wired"
            isPhoneSpeaker -> "speaker"
            activeDevice != null -> "external"
            else -> "unknown"
        }
        val deviceName = activeDevice?.productName?.toString()?.takeIf { it.isNotBlank() } ?: when (routeType) {
            "usb_dac" -> "USB DAC"
            "bluetooth" -> "Bluetooth Audio"
            "wired" -> "Wired Headphones"
            "speaker" -> "Phone Speaker"
            else -> "Unknown"
        }

        val encodings = activeDevice?.encodings ?: IntArray(0)
        val supportsFloat32Pcm = AudioFormat.ENCODING_PCM_FLOAT in encodings
        val supportsBitPerfect = Build.VERSION.SDK_INT >= 34 &&
            usbDevice != null &&
            audioManager != null &&
            runCatching {
                audioManager.getSupportedMixerAttributes(usbDevice)
                    .any { it.mixerBehavior == AudioMixerAttributes.MIXER_BEHAVIOR_BIT_PERFECT }
            }.getOrDefault(false)
        val supportsSpatializer = Build.VERSION.SDK_INT >= 32 &&
            audioManager != null &&
            runCatching {
                audioManager.spatializer.isAvailable && audioManager.spatializer.isEnabled
            }.getOrDefault(false)
        val supportsAtmosDecoder = runCatching {
            MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos.any { info ->
                !info.isEncoder && info.supportedTypes.any { t ->
                    t.equals("audio/eac3-joc", ignoreCase = true) ||
                        t.equals("audio/ac4", ignoreCase = true)
                }
            }
        }.getOrDefault(false)
        val supportsAtmosPassthrough =
            AudioFormat.ENCODING_E_AC3_JOC in encodings || AudioFormat.ENCODING_AC4 in encodings

        val isVerifiedUsbActive = bitPerfectUsbDevice != null && routedDevice?.id == bitPerfectUsbDevice?.id
        val verifiedSampleRateHz = if (isVerifiedUsbActive) verifiedBitPerfectSampleRateHz else null
        val verifiedEncoding = if (isVerifiedUsbActive) verifiedBitPerfectEncoding else null

        return mapOf(
            "deviceName" to deviceName,
            "routeType" to routeType,
            "isPhoneSpeaker" to isPhoneSpeaker,
            "isUsbDac" to isUsbDac,
            "verifiedSampleRateHz" to verifiedSampleRateHz,
            "verifiedEncoding" to verifiedEncoding,
            "supportsFloat32Pcm" to supportsFloat32Pcm,
            "supportsBitPerfect" to supportsBitPerfect,
            "supportsSpatializer" to supportsSpatializer,
            "supportsAtmosDecoder" to supportsAtmosDecoder,
            "supportsAtmosPassthrough" to supportsAtmosPassthrough
        )
    }

    private fun clearBitPerfectMixer() {
        if (Build.VERSION.SDK_INT >= 34) {
            val device = bitPerfectUsbDevice
            if (device != null) {
                val mediaAttrs = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                    .build()
                runCatching {
                    getSystemService(AudioManager::class.java)
                        ?.clearPreferredMixerAttributes(mediaAttrs, device)
                }
            }
        }
        bitPerfectUsbDevice = null
        verifiedBitPerfectSampleRateHz = null
        verifiedBitPerfectEncoding = null
    }

    private fun parseAudioEncoding(encoding: String): Int? {
        return when (encoding.trim().lowercase()) {
            "pcm_16bit", "pcm16", "16bit" -> AudioFormat.ENCODING_PCM_16BIT
            "pcm_24bit_packed", "pcm_24bit", "pcm24", "24bit" -> AudioFormat.ENCODING_PCM_24BIT_PACKED
            "pcm_32bit", "pcm32", "32bit" -> AudioFormat.ENCODING_PCM_32BIT
            "pcm_float", "float32", "pcm_f32" -> AudioFormat.ENCODING_PCM_FLOAT
            else -> null
        }
    }

    private fun formatEncodingName(encoding: Int): String {
        return when (encoding) {
            AudioFormat.ENCODING_PCM_16BIT -> "pcm_16bit"
            AudioFormat.ENCODING_PCM_24BIT_PACKED -> "pcm_24bit_packed"
            AudioFormat.ENCODING_PCM_32BIT -> "pcm_32bit"
            AudioFormat.ENCODING_PCM_FLOAT -> "pcm_float"
            else -> "encoding_$encoding"
        }
    }

    private fun setBitPerfectOutput(
        enabled: Boolean,
        sampleRateHz: Int?,
        encoding: String?
    ): Map<String, Any?> {
        if (!enabled) {
            clearBitPerfectMixer()
            return mapOf("state" to "off")
        }
        if (Build.VERSION.SDK_INT < 34) {
            return mapOf(
                "state" to "unavailable",
                "reason" to "Bit-perfect USB mixer requires Android 14 (API 34) or higher."
            )
        }
        val audioManager = getSystemService(AudioManager::class.java)
            ?: return mapOf("state" to "unavailable", "reason" to "AudioManager is unavailable.")
        val usbDevice = audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS).firstOrNull {
            it.type == AudioDeviceInfo.TYPE_USB_DEVICE || it.type == AudioDeviceInfo.TYPE_USB_HEADSET
        } ?: return mapOf("state" to "unavailable", "reason" to "No USB DAC is connected.")

        val bitPerfectAttrs = runCatching {
            audioManager.getSupportedMixerAttributes(usbDevice)
                .filter { it.mixerBehavior == AudioMixerAttributes.MIXER_BEHAVIOR_BIT_PERFECT }
        }.getOrDefault(emptyList())

        if (bitPerfectAttrs.isEmpty()) {
            return mapOf(
                "state" to "unavailable",
                "reason" to "Connected USB DAC does not advertise bit-perfect mixer attributes."
            )
        }

        val requestedEnc = encoding?.let { parseAudioEncoding(it) }
        val match = bitPerfectAttrs.firstOrNull { attr ->
            (sampleRateHz == null || attr.format.sampleRate == sampleRateHz) &&
                (requestedEnc == null || attr.format.encoding == requestedEnc)
        } ?: return mapOf(
            "state" to "unavailable",
            "reason" to "No bit-perfect mixer attribute matches sampleRateHz=$sampleRateHz, encoding=$encoding."
        )

        val mediaAttrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
            .build()

        val applied = runCatching {
            audioManager.setPreferredMixerAttributes(mediaAttrs, usbDevice, match)
        }.getOrDefault(false)

        if (!applied) {
            return mapOf(
                "state" to "unavailable",
                "reason" to "AudioManager rejected setPreferredMixerAttributes for the USB DAC."
            )
        }

        bitPerfectUsbDevice = usbDevice
        val accepted = runCatching {
            audioManager.getPreferredMixerAttributes(mediaAttrs, usbDevice)
        }.getOrNull()
        if (accepted != match || !runCatching {
            audioManager.getAudioDevicesForAttributes(mediaAttrs).singleOrNull()?.id == usbDevice.id
        }.getOrDefault(false)) {
            clearBitPerfectMixer()
            return mapOf("state" to "unavailable", "reason" to "Could not verify the selected USB mixer.")
        }
        val verifiedRate = match.format.sampleRate
        val verifiedEnc = formatEncodingName(match.format.encoding)
        verifiedBitPerfectSampleRateHz = verifiedRate
        verifiedBitPerfectEncoding = verifiedEnc

        return mapOf(
            "state" to "active",
            "sampleRateHz" to verifiedRate,
            "encoding" to verifiedEnc
        )
    }

    private fun applySevenBandDsp(
        audioSessionId: Int,
        enabled: Boolean,
        bandGainsDb: List<Double>,
        balance: Double,
        loudnessGainDb: Double,
        suspendAll: Boolean
    ): Map<String, Any> {
        if (Build.VERSION.SDK_INT < 28) {
            return mapOf("supported" to false, "active" to false, "bandCount" to 7)
        }
        val cutoffFrequencies = floatArrayOf(105f, 275f, 700f, 1700f, 4200f, 10500f, 20000f)

        if (audioSessionId <= 0 || !enabled || suspendAll) {
            val previous = dynamicsProcessing
            val cleared = runCatching { previous?.release() }.isSuccess
            dynamicsProcessing = null
            attachedDspSessionId = 0
            return mapOf("active" to false, "supported" to cleared, "bandCount" to 7)
        }
        if (audioSessionId > 0 && (dynamicsProcessing == null || attachedDspSessionId != audioSessionId)) {
            runCatching { dynamicsProcessing?.release() }
            dynamicsProcessing = null
            attachedDspSessionId = 0
            runCatching {
                val config = DynamicsProcessing.Config.Builder(
                    DynamicsProcessing.VARIANT_FAVOR_FREQUENCY_RESOLUTION,
                    2,
                    true,
                    7,
                    false,
                    0,
                    false,
                    0,
                    true
                ).build()
                for (ch in 0 until 2) {
                    val preEq = config.getPreEqByChannelIndex(ch)
                    preEq.isEnabled = true
                    for (i in 0 until 7) {
                        val band = preEq.getBand(i)
                        band.isEnabled = true
                        band.cutoffFrequency = cutoffFrequencies[i]
                        band.gain = 0f
                    }
                    val limiter = config.getLimiterByChannelIndex(ch)
                    limiter.isEnabled = true
                    limiter.threshold = -0.5f
                    limiter.ratio = 10f
                }
                dynamicsProcessing = DynamicsProcessing(0, audioSessionId, config)
                attachedDspSessionId = audioSessionId
            }
        }

        val dp = dynamicsProcessing
        if (dp == null) {
            return mapOf("supported" to false, "active" to false, "bandCount" to 7)
        }


        val clampedBalance = balance.coerceIn(-1.0, 1.0)
        val leftBalanceDb = if (clampedBalance > 0.0) {
            20.0 * log10((1.0 - clampedBalance).coerceAtLeast(0.001))
        } else {
            0.0
        }
        val rightBalanceDb = if (clampedBalance < 0.0) {
            20.0 * log10((1.0 + clampedBalance).coerceAtLeast(0.001))
        } else {
            0.0
        }
        val clampedLoudness = loudnessGainDb.coerceIn(-12.0, 6.0)

        val active = runCatching {
            dp.setInputGainbyChannel(0, (clampedLoudness + leftBalanceDb).toFloat())
            dp.setInputGainbyChannel(1, (clampedLoudness + rightBalanceDb).toFloat())

            for (ch in 0 until 2) {
                val preEq = dp.getPreEqByChannelIndex(ch)
                preEq.isEnabled = true
                for (i in 0 until 7) {
                    val band = preEq.getBand(i)
                    band.isEnabled = true
                    band.cutoffFrequency = cutoffFrequencies[i]
                    band.gain = bandGainsDb.getOrElse(i) { 0.0 }.toFloat().coerceIn(-15f, 15f)
                    dp.setPreEqBandByChannelIndex(ch, i, band)
                }
                val limiter = dp.getLimiterByChannelIndex(ch)
                limiter.isEnabled = true
                limiter.threshold = -0.5f
                limiter.ratio = 10f
                dp.setLimiterByChannelIndex(ch, limiter)
            }
            dp.enabled = true
            dp.enabled
        }.getOrDefault(false)

        if (!active) {
            runCatching { dp.release() }
            dynamicsProcessing = null
            attachedDspSessionId = 0
        }
        return mapOf("supported" to true, "active" to active, "bandCount" to 7)
    }

    private fun setSpatialAudio(enabled: Boolean, channels: Int, sampleRate: Int): Map<String, Any?> {
        if (Build.VERSION.SDK_INT < 32) {
            return mapOf(
                "state" to "unavailable",
                "reason" to "Spatializer requires Android 12L (API 32) or higher."
            )
        }
        val audioManager = getSystemService(AudioManager::class.java)
            ?: return mapOf("state" to "unavailable", "reason" to "AudioManager is unavailable.")
        val spatializer = runCatching { audioManager.spatializer }.getOrNull()
            ?: return mapOf("state" to "unavailable", "reason" to "Spatializer service is unavailable.")

        if (!spatializer.isAvailable) {
            return mapOf(
                "state" to "unavailable",
                "reason" to "Spatializer is not available on this device or audio route."
            )
        }
        if (!enabled) {
            return mapOf(
                "state" to "off",
                "reason" to if (spatializer.isEnabled) {
                    "System spatializer remains enabled in Android settings."
                } else {
                    null
                }
            )
        }
        val mask = when (channels) {
            2 -> AudioFormat.CHANNEL_OUT_STEREO
            6 -> AudioFormat.CHANNEL_OUT_5POINT1
            8 -> AudioFormat.CHANNEL_OUT_7POINT1_SURROUND
            else -> 0
        }
        val verified = mask != 0 && sampleRate > 0 && runCatching {
            spatializer.canBeSpatialized(
                AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build(),
                AudioFormat.Builder().setChannelMask(mask).setSampleRate(sampleRate)
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT).build())
        }.getOrDefault(false)
        if (!verified) return mapOf("state" to "unavailable",
            "reason" to "Android cannot verify spatial processing for this format.")
        return if (spatializer.isEnabled) {
            mapOf("state" to "active", "reason" to null)
        } else {
            mapOf(
                "state" to "unavailable",
                "reason" to "Spatial Audio is disabled in Android system settings."
            )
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

    private fun handleScanLocalAudio(result: MethodChannel.Result, requestAgain: Boolean) {
        val permission = requiredAudioPermission()
        val granted = ContextCompat.checkSelfPermission(this, permission) ==
            PackageManager.PERMISSION_GRANTED
        val access = getSharedPreferences("local_music_access", MODE_PRIVATE)
        when {
            granted -> result.success(queryLocalAudio())
            pendingScanResult != null || (!requestAgain && access.getBoolean(permission, false)) ->
                result.error("PERMISSION_DENIED", "Music access has not been granted.", null)
            else -> {
                // Remember the prompt across process restarts. A later explicit
                // Grant & rescan can ask again. An OS grant always wins above.
                access.edit().putBoolean(permission, true).apply()
                pendingScanResult = result
                try {
                    ActivityCompat.requestPermissions(this, arrayOf(permission), permissionRequestCode)
                } catch (_: RuntimeException) {
                    pendingScanResult = null
                    result.error("PERMISSION_DENIED", "Unable to request music access.", null)
                }
            }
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
