package com.soulstream.audio;

import android.content.Context;
import android.media.AudioFormat;
import android.media.MediaCodec;
import android.media.MediaExtractor;
import android.media.MediaFormat;
import android.os.SystemClock;
import android.os.ParcelFileDescriptor;

import java.io.File;
import java.io.FileDescriptor;
import java.io.IOException;
import java.io.InputStream;
import java.io.RandomAccessFile;
import java.net.URL;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.channels.FileChannel;
import javax.net.ssl.HttpsURLConnection;

/**
 * Experimental bounded, offline-to-the-renderer AAC/Opus preparation.
 * Unwired: never instantiate this from normal playback yet.
 * Only PCM16 same-rate mono/stereo routes, max four minutes / 8 MiB source /
 * 48 MiB PCM; actual compressed audio bitrate must exceed current bitrate.
 * Output must still pass a separate ambiguity-aware sample alignment gate.
 */
final class ShortLossyDecoder {
    static final long MAX_COMPRESSED = 8L * 1024 * 1024;
    static final long MAX_PCM = 48L * 1024 * 1024;
    static final long MAX_DURATION_MS = 240_000;
    private final Context context;
    interface ConnectionFactory { HttpsURLConnection open(URL uri) throws IOException; }
    private final ConnectionFactory transport;
    private final long deadline = SystemClock.elapsedRealtime() + 30_000;
    private volatile boolean cancelled;
    private volatile HttpsURLConnection connection;
    private long observedFirstInputUs=Long.MIN_VALUE, observedLastInputUs=Long.MIN_VALUE;
    private long observedFirstOutputUs=Long.MIN_VALUE, observedLastOutputUs=Long.MIN_VALUE;

    static final class Result {
        final ByteBuffer pcm;
        final String codec;
        final int measuredBitrate;
        final int rate, channels;
        Result(ByteBuffer pcm, String codec, int measuredBitrate, int rate, int channels) {
            this.pcm = pcm;
            this.codec = codec;
            this.measuredBitrate = measuredBitrate;
            this.rate = rate;
            this.channels = channels;
        }
    }

    ShortLossyDecoder(Context context) {
        this(context, uri -> (HttpsURLConnection)uri.openConnection());
    }
    ShortLossyDecoder(Context context, ConnectionFactory transport) {
        this.context=context;
        this.transport=transport;
    }

    void cancel() {
        cancelled = true;
        HttpsURLConnection c = connection;
        if (c != null) new Thread(c::disconnect, "cancel-short-lossy").start();
    }

    private void check() throws IOException {
        if (cancelled || SystemClock.elapsedRealtime() > deadline)
            throw new IOException("Short lossy preparation cancelled or timed out");
    }

    private void geometry(int rate, int channels, long durationMs, int currentBitrate)
            throws IOException {
        long bytes = durationMs * rate * channels * 2 / 1000;
        if (rate < 16000 || rate > 48000 || channels < 1 || channels > 2 ||
            durationMs < 1000 || durationMs > MAX_DURATION_MS ||
            currentBitrate <= 0 || bytes <= 0 || bytes + rate * channels / 10 > MAX_PCM ||
            context.getCacheDir().getUsableSpace() < MAX_COMPRESSED + MAX_PCM + 16777216)
            throw new IOException("Unsupported short lossy route or storage budget");
    }

    private RandomAccessFile scratch() throws IOException {
        File file = File.createTempFile("short-lossy", ".tmp", context.getCacheDir());
        RandomAccessFile access = new RandomAccessFile(file, "rw");
        if (!file.delete()) {
            access.close();
            throw new IOException("Unlinked scratch storage unavailable");
        }
        return access;
    }

    Result loadAuthorized(String rawUrl, int rate, int channels, long durationMs,
            int currentBitrate, String expectedCodec) throws IOException {
        geometry(rate, channels, durationMs, currentBitrate);
        URL uri = new URL(rawUrl);
        if (!"https".equals(uri.getProtocol()) ||
            !uri.getHost().endsWith(".googlevideo.com") ||
            uri.getUserInfo() != null || uri.getRef() != null)
            throw new IOException("Unsupported direct audio URL");
        try (RandomAccessFile source = scratch()) {
            check();
            HttpsURLConnection c = transport.open(uri);
            connection = c;
            c.setInstanceFollowRedirects(false);
            c.setConnectTimeout(5000);
            c.setReadTimeout(5000);
            try {
                if (c.getResponseCode() != 200 ||
                    c.getContentType() == null || !c.getContentType().startsWith("audio/") ||
                    c.getContentLength() > MAX_COMPRESSED)
                    throw new IOException("Direct route unavailable or outside budget");
                try (InputStream stream = c.getInputStream()) {
                    byte[] data = new byte[32768];
                    int n;
                    while ((n = stream.read(data)) != -1) {
                        check();
                        if (source.length() + n > MAX_COMPRESSED)
                            throw new IOException("Compressed budget exceeded");
                        source.write(data, 0, n);
                    }
                }
            } finally {
                c.disconnect();
                connection = null;
            }
            return decodeLocal(source.getFD(), source.length(), rate, channels,
                    durationMs, currentBitrate, expectedCodec);
        }
    }

    // Local synthetic fixture entrypoint; the production URL path never
    // exposes arbitrary filesystem reads or alternate source routes.
    Result decodeLocal(FileDescriptor source, long length, int rate, int channels,
            long durationMs, int currentBitrate, String expectedCodec) throws IOException {
        geometry(rate, channels, durationMs, currentBitrate);
        if (length <= 0 || length > MAX_COMPRESSED)
            throw new IOException("Compressed budget exceeded");
        check();
        MediaExtractor extractor = new MediaExtractor();
        try (RandomAccessFile decoded = scratch()) {
            extractor.setDataSource(source, 0, length);
            if (extractor.getTrackCount() != 1 || extractor.getDrmInitData() != null)
                throw new IOException("Expected one unprotected audio track");
            MediaFormat format = extractor.getTrackFormat(0);
            String mime = format.getString(MediaFormat.KEY_MIME);
            final String codec;
            if ("audio/mp4a-latm".equals(mime)) codec = "AAC";
            else if ("audio/opus".equals(mime)) codec = "Opus";
            else throw new IOException("Unsupported decoder");
            if (!codec.equalsIgnoreCase(expectedCodec) ||
                format.getInteger(MediaFormat.KEY_SAMPLE_RATE) != rate ||
                format.getInteger(MediaFormat.KEY_CHANNEL_COUNT) != channels ||
                !format.containsKey(MediaFormat.KEY_DURATION) ||
                Math.abs(format.getLong(MediaFormat.KEY_DURATION) / 1000 - durationMs) > 100)
                throw new IOException("Recording codec, duration or geometry differs");

            int delay = format.containsKey(MediaFormat.KEY_ENCODER_DELAY)
                ? format.getInteger(MediaFormat.KEY_ENCODER_DELAY) : 0;
            int padding = format.containsKey(MediaFormat.KEY_ENCODER_PADDING)
                ? format.getInteger(MediaFormat.KEY_ENCODER_PADDING) : 0;
            if (delay < 0 || padding < 0 || (long)delay + padding > rate / 4)
                throw new IOException("Invalid encoder trim metadata");
            int explicitTail=0;
            if ("Opus".equals(codec) && delay==0 && padding==0) {
                explicitTail=verifiedOpusTail(source,length,format,rate,channels);
            }
            extractor.selectTrack(0);
            long compressed = decode(extractor, format, mime, decoded.getChannel(), rate, channels);
            check();
            int stride = channels * 2;
            long frames = decoded.length() / stride;
            long expectedFrames = durationMs * rate / 1000;
            // Input metadata may be already consumed by Android's extractor
            // or decoder. Never apply trim twice. If raw duration does not
            // agree, accept declared trim only if its exact length agrees.
            // Metadata absence is not permission to guess priming or padding.
            long tolerance = Math.max(1, rate / 100); // 10ms including ms rounding
            long firstFrame = 0, finalFrames = frames;
            if (explicitTail>0) {
                // Android already consumed the declared Opus pre-skip when
                // first PCM begins at media time zero. Exact final container
                // padding, not an inferred excess, accounts for end samples.
                if (observedFirstOutputUs!=0)
                    throw new IOException("Opus output timeline origin not verified: "+observedFirstOutputUs);
                finalFrames=WebmOpusTail.endFrames(frames,expectedFrames,explicitTail,rate);
            } else if (Math.abs(frames - expectedFrames) > tolerance) {
                long trimmed = frames - delay - padding;
                if (delay + padding == 0 || trimmed <= 0 ||
                    Math.abs(trimmed - expectedFrames) > tolerance)
                    throw new IOException("Encoder trim could not be verified: codec="+codec+
                        " decodedFrames="+frames+" expectedFrames="+expectedFrames+
                        " encoderDelay="+delay+" encoderPadding="+padding+
                        " extractorDurationUs="+format.getLong(MediaFormat.KEY_DURATION)+
                        " firstInputUs="+observedFirstInputUs+" lastInputUs="+observedLastInputUs+
                        " firstOutputUs="+observedFirstOutputUs+" lastOutputUs="+observedLastOutputUs);
                firstFrame = delay;
                finalFrames = trimmed;
            } else if (delay + padding > tolerance &&
                    Math.abs(frames - delay - padding - expectedFrames) <= tolerance) {
                throw new IOException("Ambiguous encoder trim");
            }
            if (finalFrames <= 0 || finalFrames * stride > MAX_PCM)
                throw new IOException("PCM budget exceeded");
            // Actual elementary compressed sample bytes divided by media time,
            // not a guessed UI label or total container overhead. A >5%
            // difference is required to avoid insignificant rounding changes.
            long bitrate = compressed * 8L * rate / finalFrames;
            if (bitrate <= currentBitrate * 1.05 || bitrate > Integer.MAX_VALUE)
                throw new IOException("No verified meaningful bitrate increase");
            ByteBuffer pcm = decoded.getChannel().map(FileChannel.MapMode.READ_ONLY,
                firstFrame * stride, finalFrames * stride).order(ByteOrder.LITTLE_ENDIAN);
            return new Result(pcm, codec, (int) bitrate, rate, channels);
        } finally {
            extractor.release();
        }
    }

    private int verifiedOpusTail(FileDescriptor source,long length,MediaFormat format,
            int rate,int channels) throws IOException {
        ByteBuffer header=format.getByteBuffer("csd-0");
        ByteBuffer delay=format.getByteBuffer("csd-1");
        if (header==null || delay==null) throw new IOException("Opus codec delay unavailable");
        header=header.slice();
        delay=delay.slice().order(ByteOrder.nativeOrder());
        byte[] magic={'O','p','u','s','H','e','a','d'};
        if(header.remaining()<19 || delay.remaining()!=8)
            throw new IOException("Invalid Opus initialization data");
        for(int i=0;i<magic.length;i++) if(header.get(i)!=magic[i])
            throw new IOException("Invalid Opus identification header");
        int skip=(header.get(10)&255)|((header.get(11)&255)<<8);
        long delayNs=delay.getLong();
        if(rate!=48000 || (header.get(9)&255)!=channels || skip<=0 ||
            skip>rate/4 || delayNs<=0 || delayNs>250_000_000L ||
            Math.abs(delayNs*rate-skip*1_000_000_000L)>rate)
            throw new IOException("Contradictory Opus pre-skip/codec delay: "+skip+" / "+delayNs);
        try (ParcelFileDescriptor.AutoCloseInputStream stream=
                new ParcelFileDescriptor.AutoCloseInputStream(ParcelFileDescriptor.dup(source))) {
            return WebmOpusTail.paddingFrames(stream.getChannel().map(FileChannel.MapMode.READ_ONLY,0,length),rate);
        }
    }

    private long decode(MediaExtractor extractor, MediaFormat format, String mime,
            FileChannel output, int rate, int channels) throws IOException {
        MediaCodec decoder = MediaCodec.createDecoderByType(mime);
        long compressed = 0;
        long lastInput = Long.MIN_VALUE, lastOutput = Long.MIN_VALUE;
        long firstOutputPts = Long.MIN_VALUE, outputFrames = 0;
        try {
            decoder.configure(format, null, null, 0);
            decoder.start();
            MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
            boolean inputDone = false, verified = false;
            for (;;) {
                check();
                int index = inputDone ? -1 : decoder.dequeueInputBuffer(5000);
                if (index >= 0) {
                    ByteBuffer input = decoder.getInputBuffer(index);
                    if (input == null) throw new IOException("No codec input buffer");
                    input.clear();
                    int n = extractor.readSampleData(input, 0);
                    inputDone = n < 0;
                    long pts = inputDone ? 0 : extractor.getSampleTime();
                    if (!inputDone) {
                        if (pts < lastInput || compressed + n > MAX_COMPRESSED)
                            throw new IOException("Input timestamps or compressed budget invalid");
                        lastInput = pts;
                        if (observedFirstInputUs==Long.MIN_VALUE) observedFirstInputUs=pts;
                        observedLastInputUs=pts;
                        compressed += n;
                    }
                    decoder.queueInputBuffer(index, 0, Math.max(0, n), pts,
                        inputDone ? MediaCodec.BUFFER_FLAG_END_OF_STREAM : 0);
                    if (!inputDone) extractor.advance();
                }
                int indexOut = decoder.dequeueOutputBuffer(info, inputDone ? 10000 : 0);
                if (indexOut == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    MediaFormat actual = decoder.getOutputFormat();
                    int encoding = actual.containsKey(MediaFormat.KEY_PCM_ENCODING)
                        ? actual.getInteger(MediaFormat.KEY_PCM_ENCODING) : AudioFormat.ENCODING_PCM_16BIT;
                    if (actual.getInteger(MediaFormat.KEY_SAMPLE_RATE) != rate ||
                        actual.getInteger(MediaFormat.KEY_CHANNEL_COUNT) != channels ||
                        encoding != AudioFormat.ENCODING_PCM_16BIT)
                        throw new IOException("Decoder PCM format differs");
                    verified = true;
                } else if (indexOut >= 0) {
                    if (info.size > 0) {
                        int stride = channels * 2;
                        if (!verified || info.size % stride != 0 ||
                            output.position() + info.size > MAX_PCM ||
                            info.presentationTimeUs < lastOutput)
                            throw new IOException("Unverified PCM buffer or budget");
                        if (firstOutputPts == Long.MIN_VALUE)
                            firstOutputPts = info.presentationTimeUs;
                        long expectedPts = firstOutputPts + outputFrames * 1000000L / rate;
                        if (Math.abs(info.presentationTimeUs - expectedPts) > 50000)
                            throw new IOException("PCM timestamp discontinuity");
                        lastOutput = info.presentationTimeUs;
                        if (observedFirstOutputUs==Long.MIN_VALUE) observedFirstOutputUs=lastOutput;
                        observedLastOutputUs=lastOutput;
                        outputFrames += info.size / stride;
                        ByteBuffer pcm = decoder.getOutputBuffer(indexOut);
                        if (pcm == null) throw new IOException("No PCM buffer");
                        pcm.position(info.offset);
                        pcm.limit(info.offset + info.size);
                        while (pcm.hasRemaining()) {
                            check();
                            output.write(pcm);
                        }
                    }
                    decoder.releaseOutputBuffer(indexOut, false);
                    if ((info.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) break;
                }
            }
        } finally {
            decoder.release();
        }
        return compressed;
    }
}
