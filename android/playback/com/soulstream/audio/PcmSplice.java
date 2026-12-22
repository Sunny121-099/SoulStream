package com.soulstream.audio;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;

// Both sources must decode to identical PCM geometry. Timestamps refer to
// media frames before the single sink's gain, speed and silence processing.
public final class PcmSplice {
    private final ByteBuffer pcm;
    private final int rate, channels, stride, frames, sampleBytes;
    private int offset;
    private long nextFrame = -1;

    public PcmSplice(ByteBuffer source, int sampleRate, int channelCount) {
        this(source, sampleRate, channelCount, 2);
    }

    public PcmSplice(ByteBuffer source, int sampleRate, int channelCount, int bytes) {
        if (bytes != 2 && bytes != 4) throw new IllegalArgumentException("Unsupported PCM");
        pcm = source.slice().order(ByteOrder.LITTLE_ENDIAN);
        rate = sampleRate;
        channels = channelCount;
        sampleBytes = bytes;
        stride = channels * bytes;
        frames = pcm.remaining() / stride;
    }

    private long frame(long timeUs) {
        return Math.round(timeUs * (rate / 1000000.0));
    }

    // Executed on a worker, never on the renderer. Match a half-second of
    // audio, rejecting silence, phase inversion, alternate masters and edits.
    public boolean align(ByteBuffer reference, long timeUs) {
        ByteBuffer ref = reference.slice().order(ByteOrder.LITTLE_ENDIAN);
        int length = ref.remaining() / stride;
        int start = (int) frame(timeUs);
        if (length < rate / 5 || start < 0 || start >= frames) return false;
        int radius = rate / 10;
        double best = 0;
        int bestShift = 0;
        for (int shift = Math.max(-radius, -start);
             shift <= Math.min(radius, frames - length - start); shift++) {
            double fit = score(ref, start + shift, length, Math.max(1, length / 256));
            if (fit > best) {
                best = fit;
                bestShift = shift;
            }
        }
        if (best < .95 || score(ref, start + bestShift, length, 1) < .95) return false;
        offset = bestShift;
        return true;
    }

    private double score(ByteBuffer ref, int start, int count, int step) {
        double xx = 0, yy = 0, xy = 0;
        for (int i = 0; i < count; i += step) {
            for (int channel = 0; channel < channels; ++channel) {
                int a = i * stride + channel * sampleBytes;
                int b = (start + i) * stride + channel * sampleBytes;
                double x = sampleBytes == 2 ? ref.getShort(a) : 32768.0 * ref.getFloat(a);
                double y = sampleBytes == 2 ? pcm.getShort(b) : 32768.0 * pcm.getFloat(b);
                if (Double.isNaN(x) || Double.isInfinite(x) || Double.isNaN(y) || Double.isInfinite(y)) return -1;
                xx += x*x;
                yy += y*y;
                xy += x*y;
            }
        }
        double floor = 100.0 * 100 * channels * count / step;
        if (xx < floor || yy < floor) return -1;
        // Reject level differences above approximately 1 dB.
        if (yy / xx < .8 || yy / xx > 1.25) return 0;
        return xy / Math.sqrt(xx * yy);
    }

    public void seek() {
        nextFrame = -1;
    }

    // Null keeps the caller's original buffer intact. A slice contains exactly
    // one input buffer's worth of samples, with no mixed or duplicated frames.
    public ByteBuffer replace(ByteBuffer input, long timeUs) {
        if (input.remaining() % stride != 0) return null;
        int count = input.remaining() / stride;
        long start = frame(timeUs) + offset;
        if (start < 0 || count == 0 || start + count > frames) return null;
        if (nextFrame != -1 && Math.abs(start - nextFrame) <= 1) start = nextFrame;
        if (start + count > frames) return null;
        ByteBuffer original = input.slice().order(ByteOrder.LITTLE_ENDIAN);
        double correlation = score(original, (int)start, count, 1);
        if (correlation < .9) return null;
        nextFrame = start + count;
        ByteBuffer data = pcm.duplicate();
        data.position((int)start * stride);
        data.limit((int)nextFrame * stride);
        return data.slice().order(ByteOrder.LITTLE_ENDIAN);
    }
}
