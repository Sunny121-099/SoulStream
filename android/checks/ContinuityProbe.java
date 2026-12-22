package com.soulstream.audio;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;

// Android runtime probe. A deterministic, non-repeating stereo signal lets
// us check every emitted frame against the original media clock.
public final class ContinuityProbe {
    static final int RATE = 44100;
    static final int DELAY = 465;
    static int sample(int slot) {
        int x = slot * 1103515245 + 12345;
        x ^= x >>> 15;
        x *= 0x75d15d59;
        return (x >> 18);
    }
    static ByteBuffer audio(int start, int frames, boolean degraded) {
        ByteBuffer b = ByteBuffer.allocateDirect(frames * 4).order(ByteOrder.LITTLE_ENDIAN);
        for (int i = 0; i < frames * 2; ++i) {
            int s = sample(start * 2 + i);
            b.putShort((short)(degraded ? s & ~31 : s));
        }
        b.flip();
        return b;
    }
    static ByteBuffer floatAudio(int start, int frames, boolean degraded) {
        ByteBuffer bytes = ByteBuffer.allocateDirect(frames * 8).order(ByteOrder.LITTLE_ENDIAN);
        for (int i = 0; i < frames * 2; ++i) {
            int s = sample(start * 2 + i);
            // Exact lower eight bits deliberately distinguish 24-bit source
            // from the reference's rounded/downsampled 16-bit values.
            int highRes = (s << 8) | ((start * 2 + i) & 255);
            bytes.putFloat((degraded ? ((s & ~31) << 8) : highRes) / 8388608f);
        }
        bytes.flip();
        return bytes;
    }
    static long time(int frame) { return Math.round(frame * 1e6 / RATE); }
    static void check(boolean condition, String message) {
        if (!condition) throw new AssertionError(message);
    }
    public static void main(String[] args) {
        // Offset in the decoded file compensates for encoder priming.
        ByteBuffer lossless = audio(-DELAY, 101 * RATE, false);
        PcmSplice job = new PcmSplice(lossless, RATE, 2);
        int pressed = 94 * RATE;
        check(job.align(audio(pressed, RATE / 2, true), time(pressed)), "Failed to align");
        int ready = 98 * RATE;
        int next = ready - 4096;
        for (int block = -4; block < 80; ++block) {
            int frame = ready + block * 1024;
            ByteBuffer input = audio(frame, 1024, true);
            ByteBuffer output = block < 0 ? input : job.replace(input, time(frame));
            check(output != null && output.remaining() == 4096, "Short buffer");
            for (int i = 0; i < 1024; ++i) {
                for (int ch = 0; ch < 2; ++ch) {
                    int expected = sample(next * 2 + ch);
                    check(output.getShort() == (block < 0 ? expected & ~31 : expected),
                            "Dropped, repeated or wrong frame");
                }
                ++next;
            }
        }
        job.seek();
        check(job.replace(audio(7 * RATE, 1024, true), 7000000).getShort() ==
                sample(14 * RATE), "Wrong sample after seek");
        check(job.replace(audio(43 * RATE, 1024, true), 8000000) == null, "Accepted a wrong edit");
        check(!new PcmSplice(lossless, RATE, 2).align(
            audio(82 * RATE, RATE / 2, true), time(pressed)), "Accepted wrong recording");
        check(!new PcmSplice(lossless, RATE, 2).align(
            ByteBuffer.allocate(RATE * 2), time(pressed)), "Silence is not evidence");
        ByteBuffer hiRes = floatAudio(-DELAY, 14 * RATE, false);
        PcmSplice floating = new PcmSplice(hiRes, RATE, 2, 4);
        check(floating.align(floatAudio(4 * RATE, RATE / 2, true), time(4 * RATE)),
            "Float reference misaligned");
        int frame = 6 * RATE;
        ByteBuffer output = floating.replace(floatAudio(frame, 1024, true), time(frame));
        check(output != null && output.remaining() == 8192, "Wrong float buffer");
        ByteBuffer expected = floatAudio(frame, 1024, false);
        while (expected.hasRemaining()) {
            check(Float.floatToIntBits(output.getFloat()) == Float.floatToIntBits(expected.getFloat()),
                "Lost high precision or switched timestamp");
        }
        floating.seek();
        check(floating.replace(floatAudio(8 * RATE, 1024, true), time(9 * RATE)) == null,
            "Float wrong recording accepted");
        System.out.println("PASS: 86016 stereo frames, 24-bit float samples, live handoff, seek, edit and silence rejection");
    }
}
