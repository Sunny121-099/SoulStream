package com.soulstream.app

import android.media.audiofx.Visualizer
import kotlin.math.sqrt

internal class PlaybackPulse {
    private var session = 0
    private var capture: Visualizer? = null
    private var fft = ByteArray(0)

    fun read(sessionId: Int): Double {
        if (sessionId <= 0) {
            release()
            return 0.0
        }
        if (session != sessionId) {
            release()
            session = sessionId
            try {
                val visualizer = Visualizer(sessionId)
                capture = visualizer
                val limits = Visualizer.getCaptureSizeRange()
                visualizer.captureSize = 512.coerceIn(limits[0], limits[1])
                fft = ByteArray(visualizer.captureSize)
                visualizer.enabled = true
            } catch (_: Exception) {
                capture?.release()
                capture = null
            }
        }
        val visualizer = capture ?: return 0.0
        if (visualizer.getFft(fft) != Visualizer.SUCCESS) return 0.0
        var sum = 0.0
        for (index in 1..4) {
            val real = fft[index * 2].toDouble()
            val imaginary = fft[index * 2 + 1].toDouble()
            sum += real * real + imaginary * imaginary
        }
        return (sqrt(sum / 4) / 90).coerceIn(0.0, 1.0)
    }

    fun release() {
        capture?.release()
        capture = null
        session = 0
    }
}
