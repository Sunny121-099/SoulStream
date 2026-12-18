package com.soulstream.audio;

import android.content.Context;
import android.media.AudioFormat;
import android.media.MediaCodec;
import android.media.MediaExtractor;
import android.media.MediaFormat;
import android.os.SystemClock;

import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.io.RandomAccessFile;
import java.net.URL;
import java.nio.ByteBuffer;
import java.nio.channels.FileChannel;
import javax.net.ssl.HttpsURLConnection;

// Temporary files are private and unlinked immediately after opening.
// No persistent downloads, redirects, cleartext or protected manifests.
final class LosslessDecoder {
    private static final long LIMIT = 120L * 1024 * 1024;
    private final Context context;
    private volatile HttpsURLConnection request;
    private volatile boolean cancelled;
    private final long deadline = SystemClock.elapsedRealtime() + 90000;
    String codec;

    LosslessDecoder(Context context) { this.context = context; }

    void cancel() {
        cancelled = true;
        HttpsURLConnection active = request;
        if (active != null) new Thread(active::disconnect, "cancel-upgrade").start();
    }

    private void check() throws IOException {
        if (cancelled || SystemClock.elapsedRealtime() > deadline)
            throw new IOException("Lossless preparation timed out");
    }

    private RandomAccessFile scratch() throws IOException {
        File file = File.createTempFile("upgrade", ".tmp", context.getCacheDir());
        RandomAccessFile fd = new RandomAccessFile(file, "rw");
        if (!file.delete()) {
            fd.close();
            throw new IOException("Temporary audio storage unavailable");
        }
        return fd;
    }

    ByteBuffer load(String url, int rate, int channels, long durationMs) throws IOException {
        long bytes = durationMs * rate * channels * 2 / 1000;
        if (durationMs < 1000 || bytes <= 0 || bytes > LIMIT ||
                context.getCacheDir().getUsableSpace() < bytes * 2 + 16777216)
            throw new IOException("Not enough temporary space for this recording");
        try (RandomAccessFile source = scratch(); RandomAccessFile decoded = scratch()) {
            check();
            HttpsURLConnection conn = (HttpsURLConnection) new URL(url).openConnection();
            request = conn;
            conn.setInstanceFollowRedirects(false);
            conn.setConnectTimeout(8000);
            conn.setReadTimeout(10000);
            try {
                if (conn.getResponseCode() != 200)
                    throw new IOException("Source did not provide a full lossless stream");
                try (InputStream stream = conn.getInputStream()) {
                    byte[] chunk = new byte[65536];
                    int count;
                    while ((count = stream.read(chunk)) != -1) {
                        check();
                        if (source.length() + count > LIMIT) throw new IOException("Source too large");
                        source.write(chunk, 0, count);
                    }
                }
            } finally {
                conn.disconnect();
                request = null;
            }
            check();
            source.seek(0);
            MediaExtractor extractor = new MediaExtractor();
            try {
                extractor.setDataSource(source.getFD(), 0, source.length());
                if (extractor.getTrackCount() != 1 || extractor.getDrmInitData() != null)
                    throw new IOException("No single authorized lossless track");
                MediaFormat format = extractor.getTrackFormat(0);
                String mime = format.getString(MediaFormat.KEY_MIME);
                checkFormat(format, rate, channels);
                if (!format.containsKey(MediaFormat.KEY_DURATION) ||
                    Math.abs(format.getLong(MediaFormat.KEY_DURATION) / 1000 - durationMs) > 250)
                    throw new IOException("Recording duration differs");
                extractor.selectTrack(0);
                if ("audio/flac".equals(mime)) {
                    codec = "FLAC";
                    decodeFlac(extractor, format, decoded.getChannel(), rate, channels);
                } else if ("audio/raw".equals(mime) && source.readInt() == 0x52494646) {
                    codec = "WAV";
                    ByteBuffer sample = ByteBuffer.allocateDirect(262144);
                    while (true) {
                        check();
                        sample.clear();
                        int n = extractor.readSampleData(sample, 0);
                        if (n < 0) break;
                        sample.position(0);
                        sample.limit(n);
                        append(decoded.getChannel(), sample);
                        if (!extractor.advance()) break;
                    }
                } else throw new IOException("Lossless format cannot be verified");
            } finally {
                extractor.release();
            }
            if (Math.abs(decoded.length() - bytes) > rate * channels / 2)
                throw new IOException("Incomplete lossless recording");
            return decoded.getChannel().map(FileChannel.MapMode.READ_ONLY, 0, decoded.length()).load();
        }
    }

    private static void checkFormat(MediaFormat format, int rate, int channels) throws IOException {
        if (format.getInteger(MediaFormat.KEY_SAMPLE_RATE) != rate ||
                format.getInteger(MediaFormat.KEY_CHANNEL_COUNT) != channels ||
                (format.containsKey(MediaFormat.KEY_PCM_ENCODING) &&
                 format.getInteger(MediaFormat.KEY_PCM_ENCODING) != AudioFormat.ENCODING_PCM_16BIT))
            throw new IOException("Sample rate or output format differs");
    }

    private static void append(FileChannel fd, ByteBuffer data) throws IOException {
        if (fd.position() + data.remaining() > LIMIT) throw new IOException("Recording too large");
        while (data.hasRemaining()) fd.write(data);
    }

    private void decodeFlac(MediaExtractor extractor, MediaFormat format, FileChannel fd,
                            int rate, int channels) throws IOException {
        MediaCodec decoder = MediaCodec.createDecoderByType("audio/flac");
        try {
            decoder.configure(format, null, null, 0);
            decoder.start();
            MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
            boolean done = false;
            for (;;) {
                check();
                int index = done ? -1 : decoder.dequeueInputBuffer(5000);
                if (index >= 0) {
                    ByteBuffer input = decoder.getInputBuffer(index);
                    input.clear();
                    int n = extractor.readSampleData(input, 0);
                    done = n < 0;
                    decoder.queueInputBuffer(index, 0, Math.max(0, n),
                        done ? 0 : extractor.getSampleTime(),
                        done ? MediaCodec.BUFFER_FLAG_END_OF_STREAM : 0);
                    if (!done) extractor.advance();
                }
                int output = decoder.dequeueOutputBuffer(info, done ? 10000 : 0);
                if (output == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    checkFormat(decoder.getOutputFormat(), rate, channels);
                } else if (output >= 0) {
                    if (info.size > 0) append(fd, decoder.getOutputBuffer(output));
                    decoder.releaseOutputBuffer(output, false);
                    if ((info.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) break;
                }
            }
        } finally {
            decoder.release();
        }
    }
}
