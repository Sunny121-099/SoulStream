package com.soulstream.audio;

import androidx.media3.common.C;
import androidx.media3.common.Format;
import androidx.media3.common.util.ParsableByteArray;
import androidx.media3.exoplayer.source.SampleQueue;
import androidx.media3.exoplayer.upstream.DefaultAllocator;

/** Exercise the installed APK's actual Media3 sample retention and miss paths. */
public final class BackBufferProbe {
    private static final long SECOND = 1_000_000L;

    public static void main(String[] args) {
        SampleQueue samples = SampleQueue.createWithoutDrm(new DefaultAllocator(true, 65536));
        samples.format(new Format.Builder().setSampleMimeType("audio/raw")
                .setChannelCount(2).setSampleRate(44100).setPcmEncoding(C.ENCODING_PCM_16BIT).build());
        // Synthetic time markers, one per second. This tests seek coverage, not sound.
        for (int second = 0; second <= 120; second++) {
            samples.sampleData(new ParsableByteArray(new byte[4]), 4, 0);
            samples.sampleMetadata(second * SECOND, C.BUFFER_FLAG_KEY_FRAME, 4, 0, null);
        }
        if (!samples.seekTo(94 * SECOND, false)) throw new AssertionError("initial seek");
        samples.discardTo((94 - 45) * SECOND, false, true);
        if (samples.getFirstIndex() == 0 || !samples.seekTo(70 * SECOND, false)
                || samples.getReadIndex() != 70) throw new AssertionError("retained seek");
        if (samples.seekTo(4 * SECOND, false) || samples.seekTo(163 * SECOND, false)) {
            throw new AssertionError("evicted or unloaded sample treated as available");
        }
        samples.reset();
        if (samples.seekTo(70 * SECOND, false)) throw new AssertionError("stale source");
        System.out.println("Media3 sample queue passed: 94 to 70 retained, 4 evicted, 163 missing, reset empty");
    }
}
