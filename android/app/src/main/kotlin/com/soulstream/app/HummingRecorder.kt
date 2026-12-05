package com.soulstream.app

import android.content.Context
import android.media.MediaRecorder
import android.os.Build
import android.os.Handler
import android.os.Looper
import java.io.File

internal class HummingRecorder(private val context: Context) {
    private val handler = Handler(Looper.getMainLooper())
    private val finish = Runnable { stop() }
    private var recorder: MediaRecorder? = null
    private var file: File? = null

    @Suppress("DEPRECATION")
    fun start() {
        discard()
        val clip = File.createTempFile("soul-hum-", ".m4a", context.cacheDir)
        file = clip
        try {
            val capture = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                MediaRecorder(context)
            } else {
                MediaRecorder()
            }
            recorder = capture
            capture.setAudioSource(MediaRecorder.AudioSource.MIC)
            capture.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            capture.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
            capture.setAudioChannels(1)
            capture.setAudioSamplingRate(44100)
            capture.setAudioEncodingBitRate(64000)
            capture.setOutputFile(clip.absolutePath)
            capture.prepare()
            capture.start()
            handler.postDelayed(finish, 12_000)
        } catch (error: Exception) {
            discard()
            throw error
        }
    }

    private fun stop() {
        handler.removeCallbacks(finish)
        val capture = recorder ?: return
        recorder = null
        try {
            capture.stop()
        } catch (_: RuntimeException) {
            file?.delete()
        } finally {
            capture.release()
        }
    }

    fun take(): ByteArray? {
        stop()
        val clip = file ?: return null
        return try {
            if (clip.length() in 128L..(192L * 1024)) clip.readBytes() else null
        } finally {
            discard()
        }
    }

    fun discard() {
        stop()
        file?.delete()
        file = null
    }
}
