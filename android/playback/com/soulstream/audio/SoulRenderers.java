package com.soulstream.audio;

import android.content.Context;
import android.media.AudioDeviceInfo;
import android.media.AudioManager;
import android.net.ConnectivityManager;
import android.net.NetworkCapabilities;
import android.os.Build;

import androidx.media3.common.AudioAttributes;
import androidx.media3.common.C;
import androidx.media3.common.Format;
import androidx.media3.common.util.UnstableApi;
import androidx.media3.exoplayer.DefaultRenderersFactory;
import androidx.media3.exoplayer.ExoPlayer;
import androidx.media3.exoplayer.analytics.AnalyticsListener;
import androidx.media3.exoplayer.audio.AudioSink;
import androidx.media3.exoplayer.audio.ForwardingAudioSink;

import java.io.IOException;
import java.nio.ByteBuffer;
import java.util.HashMap;
import java.util.Map;
import java.util.WeakHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

@UnstableApi
public final class SoulRenderers extends DefaultRenderersFactory implements AnalyticsListener {
    // Accessed only on the application looper. A crossfade can have two players.
    private static final Map<ExoPlayer, SoulRenderers> players = new WeakHashMap<>();
    private static final ExecutorService work = Executors.newSingleThreadExecutor();
    private static final ExecutorService lossyWork = Executors.newSingleThreadExecutor(r -> {
        Thread t=new Thread(() -> {
            android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_BACKGROUND);
            r.run();
        },"higher-lossy");
        return t;
    });
    private static boolean useFloat;
    private final Context context;
    private volatile Format input;
    private volatile Upgrade upgrade;
    private volatile HigherLossyJob higherLossy;
    private AudioSink.AudioTrackConfig track;
    private int preferredId = -1;

    public SoulRenderers(Context context) {
        super(context);
        this.context = context.getApplicationContext();
        setEnableAudioFloatOutput(useFloat);
    }

    public void attach(ExoPlayer player) {
        players.put(player, this);
        player.addAnalyticsListener(this);
    }

    public static void resetSource(ExoPlayer player, boolean release) {
        SoulRenderers factory = release ? players.remove(player) : players.get(player);
        if (factory != null) {
            factory.cancel();
            factory.cancelHigherLossy();
            factory.input = null;
        }
    }

    @Override public void onAudioTrackInitialized(EventTime event, AudioSink.AudioTrackConfig config) {
        track = config;
    }
    @Override public void onAudioTrackReleased(EventTime event, AudioSink.AudioTrackConfig config) {
        if (track == config) {
            track = null;
            cancelHigherLossy();
        }
    }

    private void cancel() {
        Upgrade old = upgrade;
        upgrade = null;
        if (old != null) {
            old.cancelled = true;
            old.decoder.cancel();
        }
    }

    private void cancelHigherLossy() {
        HigherLossyJob old=higherLossy;
        higherLossy=null;
        if (old!=null) old.cancel();
    }

    private static boolean strongNetwork(Context context) {
        ConnectivityManager cm=context.getSystemService(ConnectivityManager.class);
        NetworkCapabilities n=cm==null ? null : cm.getNetworkCapabilities(cm.getActiveNetwork());
        return n!=null && n.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED) &&
            n.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) &&
            n.getLinkDownstreamBandwidthKbps()>=5000;
    }

    private static ExoPlayer find(int session) {
        if (session <= 0) return null;
        for (ExoPlayer player : players.keySet()) {
            if (player.getAudioSessionId() == session) return player;
        }
        return null;
    }

    // Public boundary uses Android/JDK types only.
    public static Map<String, Object> command(String name, int session, Map<String, Object> args) {
        Map<String, Object> result = new HashMap<>();
        if (name.equals("configureOutput")) useFloat = Boolean.TRUE.equals(args.get("float"));
        ExoPlayer player = find(session);
        if (player == null) {
            result.put("reason", "Waiting for a live audio session");
            return result;
        }
        SoulRenderers factory = players.get(player);
        Format input = factory.input;
        AudioSink.AudioTrackConfig track = factory.track;
        if (name.equals("configureOutput")) {
            AudioDeviceInfo usb = null;
            boolean prefer = Boolean.TRUE.equals(args.get("usb"));
            if (prefer) {
                AudioManager am = factory.context.getSystemService(AudioManager.class);
                for (AudioDeviceInfo device : am.getDevices(AudioManager.GET_DEVICES_OUTPUTS)) {
                    if (device.getType() == AudioDeviceInfo.TYPE_USB_DEVICE ||
                            device.getType() == AudioDeviceInfo.TYPE_USB_HEADSET) {
                        usb = device;
                        break;
                    }
                }
            }
            int id = usb == null ? -1 : usb.getId();
            if (factory.preferredId != id) {
                player.setPreferredAudioDevice(usb);
                factory.preferredId = id;
            }
            result.put("usbRequested", usb != null);
            if (Build.VERSION.SDK_INT >= 32) {
                boolean spatial = Boolean.TRUE.equals(args.get("spatial"));
                AudioAttributes old = player.getAudioAttributes();
                int behavior = spatial ? C.SPATIALIZATION_BEHAVIOR_AUTO : C.SPATIALIZATION_BEHAVIOR_NEVER;
                if (old.spatializationBehavior != behavior) {
                    player.setAudioAttributes(new AudioAttributes.Builder()
                        .setContentType(old.contentType).setUsage(old.usage).setFlags(old.flags)
                        .setAllowedCapturePolicy(old.allowedCapturePolicy)
                        .setSpatializationBehavior(behavior).build(), false);
                }
            }
            if (track != null) {
                result.put("rate", track.sampleRate);
                result.put("encoding", track.encoding);
                result.put("offload", track.offload || track.tunneling);
                result.put("stereo", track.channelConfig == android.media.AudioFormat.CHANNEL_OUT_STEREO);
            }
            if (input != null) {
                result.put("inputRate", input.sampleRate);
                result.put("inputPcm", input.pcmEncoding);
                result.put("channels", input.channelCount);
            }
            return result;
        }
        String token = (String)args.get("token");
        Upgrade job = factory.upgrade;
        if (name.equals("cancelUpgrade")) {
            if (job != null && job.token.equals(token)) factory.cancel();
            return result;
        }
        boolean compatible = track != null && !track.offload && !track.tunneling &&
            input != null && (input.pcmEncoding == C.ENCODING_PCM_16BIT ||
                input.pcmEncoding == C.ENCODING_PCM_FLOAT) &&
            track.encoding == input.pcmEncoding &&
            input.channelCount >= 1 && input.channelCount <= 2 &&
            input.sampleRate >= 16000 && input.sampleRate <= 96000 &&
            track.sampleRate == input.sampleRate && player.getDuration() > 0;
        if (name.equals("cancelHigherLossy")) {
            HigherLossyJob old=factory.higherLossy;
            if (old!=null && old.token.equals(token)) factory.cancelHigherLossy();
            return result;
        }
        boolean higherCompatible=compatible && input.pcmEncoding==C.ENCODING_PCM_16BIT &&
            input.sampleRate<=48000 && player.getDuration()<=ShortLossyDecoder.MAX_DURATION_MS &&
            player.getDuration()>=1000 && player.isPlaying() &&
            player.getPlaybackState()==ExoPlayer.STATE_READY && strongNetwork(factory.context);
        if (name.equals("higherLossyCapability")) {
            result.put("eligible",higherCompatible && factory.upgrade==null &&
                player.getBufferedPosition()-player.getCurrentPosition()>=8000);
            return result;
        }
        if (name.equals("prepareHigherLossy")) {
            if (!higherCompatible || factory.upgrade!=null ||
                factory.higherLossy!=null || token==null ||
                player.getBufferedPosition()-player.getCurrentPosition()<8000 ||
                !(args.get("originalBitrate") instanceof Number) ||
                !(args.get("url") instanceof String) || !(args.get("codec") instanceof String)) {
                result.put("reason","Higher quality unavailable");
                return result;
            }
            int bitrate=((Number)args.get("originalBitrate")).intValue();
            HigherLossyJob fresh=new HigherLossyJob(token,factory.context,input.sampleRate,input.channelCount);
            factory.higherLossy=fresh;
            long duration=player.getDuration();
            lossyWork.execute(() -> fresh.prepare((String)args.get("url"),duration,
                bitrate,(String)args.get("codec")));
            return result;
        }
        if (name.equals("higherLossyStatus")) {
            HigherLossyJob old=factory.higherLossy;
            if (old==null || !old.token.equals(token)) {
                result.put("reason","Audio session changed");
            } else if (!higherCompatible || old.failure!=null ||
                    input.sampleRate!=old.rate || input.channelCount!=old.channels) {
                result.put("reason","Original quality kept");
                factory.cancelHigherLossy();
            } else if (old.firstUs>=0 && player.getCurrentPosition()*1000>=old.firstUs &&
                    old.decoded!=null) {
                result.put("active",true);
                result.put("codec",old.decoded.codec);
                result.put("bitrate",old.decoded.measuredBitrate);
            }
            return result;
        }
        if (name.equals("upgradeCapability")) {
            if (Boolean.TRUE.equals(args.get("background"))) {
                ConnectivityManager cm = factory.context.getSystemService(ConnectivityManager.class);
                NetworkCapabilities network = cm == null ? null :
                    cm.getNetworkCapabilities(cm.getActiveNetwork());
                compatible &= network != null &&
                    network.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED) &&
                    network.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED);
            }
            if (compatible) {
                result.put("rate", input.sampleRate);
                result.put("channels", input.channelCount);
            }
            result.put("maxDepth", compatible ?
                (input.pcmEncoding == C.ENCODING_PCM_FLOAT ? 24 : 16) : 0);
            return result;
        }
        if (name.equals("prepareUpgrade")) {
            factory.cancelHigherLossy();
            if (job != null && job.token.equals(token)) return result;
            factory.cancel();
            int expectedDepth = args.get("bitDepth") instanceof Number
                    ? ((Number)args.get("bitDepth")).intValue() : 0;
            if (!compatible || (expectedDepth == 24 && input.pcmEncoding != C.ENCODING_PCM_FLOAT)) {
                result.put("reason", "Seamless switching is unavailable on this output");
                return result;
            }
            Upgrade fresh = new Upgrade(token, factory.context, input.sampleRate, input.channelCount,
                input.pcmEncoding, expectedDepth);
            factory.upgrade = fresh;
            long duration = player.getDuration();
            work.execute(() -> fresh.prepare((String)args.get("url"), duration));
            return result;
        }
        if (job == null || !job.token.equals(token)) {
            result.put("reason", "Audio session changed");
        } else if (job.failure != null) {
            result.put("reason", job.failure);
            factory.cancel();
        } else if (!compatible || input.pcmEncoding != job.encoding ||
                    input.sampleRate != job.rate || input.channelCount != job.channels) {
            result.put("reason", "Audio output changed. Original stream kept.");
            factory.cancel();
        } else if (job.firstUs >= 0 && player.getCurrentPosition() * 1000 >= job.firstUs) {
            result.put("codec", job.decoder.codec);
            result.put("rate", job.rate);
            result.put("bitDepth", job.decoder.bitDepth);
            result.put("active", true);
        }
        return result;
    }

    @Override protected AudioSink buildAudioSink(Context context, boolean floating, boolean params) {
        return new ForwardingAudioSink(super.buildAudioSink(context, floating, params)) {
            private ByteBuffer pending;
            private long offsetUs;
            @Override public void configure(Format format, int size, int[] channels)
                    throws ConfigurationException {
                super.configure(format, size, channels);
                input = format;
            }
            @Override public void setOutputStreamOffsetUs(long offset) {
                super.setOutputStreamOffsetUs(offset);
                offsetUs = offset;
            }
            @Override public void flush() {
                pending = null;
                Upgrade job = upgrade;
                if (job != null) job.flush();
                cancelHigherLossy();
                super.flush();
            }
            @Override public boolean handleBuffer(ByteBuffer buffer, long pts, int units)
                    throws InitializationException, WriteException {
                // Media3 retries partial writes with the same input object.
                if (pending == null) {
                    Upgrade job = upgrade;
                    if (job != null && input != null) {
                        pending = job.choose(input, buffer, pts - offsetUs);
                    } else {
                        HigherLossyJob higher=higherLossy;
                        if (higher!=null && input!=null) pending=higher.choose(input,buffer,pts-offsetUs);
                    }
                    if (pending == null) pending = buffer;
                }
                boolean consumed = super.handleBuffer(pending, pts, units);
                if (consumed) {
                    buffer.position(buffer.limit());
                    pending = null;
                }
                return consumed;
            }
        };
    }


    private static final class HigherLossyJob {
        final String token;
        final ShortLossyDecoder decoder;
        final int rate, channels;
        final ByteBuffer first, second;
        volatile boolean cancelled, firstCaptured, secondCaptured;
        volatile long firstStartUs, secondStartUs, firstUs = -1;
        volatile String failure;
        volatile ShortLossySplice splice;
        volatile ShortLossyDecoder.Result decoded;

        HigherLossyJob(String token, Context context, int rate, int channels) {
            this.token=token;
            this.rate=rate;
            this.channels=channels;
            decoder=new ShortLossyDecoder(context);
            first=ByteBuffer.allocate(rate*channels);
            second=ByteBuffer.allocate(rate*channels);
        }

        void cancel() {
            cancelled=true;
            decoder.cancel();
            ShortLossySplice current=splice;
            if (current!=null) current.cancel();
        }

        void prepare(String url,long duration,int originalBitrate,String codec) {
            try {
                if (cancelled) return;
                ShortLossyDecoder.Result result=decoder.loadAuthorized(url,rate,channels,
                    duration,originalBitrate,codec);
                for (int i=0; !secondCaptured && !cancelled && i<50; i++)
                    android.os.SystemClock.sleep(100);
                if (cancelled) return;
                if (!secondCaptured) {
                    failure="Could not capture two independent reference windows";
                    return;
                }
                ShortLossySplice ready=ShortLossySplice.verified(result.pcm,rate,channels,
                    first,firstStartUs,second,secondStartUs);
                if (cancelled) return;
                if (ready==null) {
                    failure="Could not verify a unique same-recording offset";
                    return;
                }
                decoded=result;
                splice=ready;
            } catch (IOException | RuntimeException | OutOfMemoryError error) {
                failure="Higher quality not safely available";
            }
        }

        private boolean capture(ByteBuffer target,ByteBuffer input) {
            ByteBuffer part=input.duplicate();
            part.limit(part.position()+Math.min(target.remaining(),part.remaining()));
            target.put(part);
            if (target.hasRemaining()) return false;
            target.flip();
            return true;
        }

        ByteBuffer choose(Format input,ByteBuffer data,long us) {
            if (cancelled || failure!=null || us<0 || !data.hasRemaining()) return null;
            if (input.sampleRate!=rate || input.channelCount!=channels ||
                input.pcmEncoding!=C.ENCODING_PCM_16BIT) {
                failure="Audio format changed";
                return null;
            }
            if (!firstCaptured) {
                if (first.position()==0) firstStartUs=us;
                firstCaptured=capture(first,data);
                return null;
            }
            if (!secondCaptured) {
                if (us-firstStartUs<1_500_000L) return null;
                if (second.position()==0) secondStartUs=us;
                secondCaptured=capture(second,data);
                return null;
            }
            ShortLossySplice ready=splice;
            if (ready==null) return null;
            boolean fully=ready.fullySwitched();
            ByteBuffer next=ready.replace(data,us);
            if (next==null) {
                failure="Could not maintain sample-aligned higher quality";
                return null;
            }
            if (fully && firstUs<0) firstUs=us;
            return next;
        }
    }

    private static final class Upgrade {
        final String token;
        final LosslessDecoder decoder;
        final int rate, channels, sampleBytes, encoding, expectedDepth;

        private final ByteBuffer reference;
        private long startUs;
        private volatile boolean captured, cancelled;
        private volatile PcmSplice splice;
        private volatile long firstUs = -1;
        private volatile String failure;
        private int rejected;
        private long checkStartUs = -1;

        Upgrade(String token, Context context, int rate, int channels,
                int encoding, int expectedDepth) {
            this.token = token;
            this.rate = rate;
            this.channels = channels;
            this.encoding = encoding;
            this.expectedDepth = expectedDepth;
            this.sampleBytes = encoding == C.ENCODING_PCM_FLOAT ? 4 : 2;
            decoder = new LosslessDecoder(context);
            reference = ByteBuffer.allocate(rate * channels * sampleBytes / 2);
        }

        void prepare(String url, long duration) {
            try {
                if (cancelled) return;
                ByteBuffer decoded = decoder.load(url, rate, channels, sampleBytes, expectedDepth, duration);
                if (cancelled) return;
                PcmSplice candidate = new PcmSplice(decoded, rate, channels, sampleBytes);
                for (int i = 0; !captured && !cancelled && i < 900; ++i)
                    android.os.SystemClock.sleep(100);
                if (cancelled) return;
                if (!captured || !candidate.align(reference, startUs)) {
                    failure = "Could not verify the same recording and edit";
                    return;
                }
                splice = candidate;
            } catch (IOException error) {
                failure = "Could not load or verify this lossless recording";
            } catch (RuntimeException | OutOfMemoryError error) {
                failure = "Lossless decoding is unavailable on this device";
            }
        }

        void flush() {
            firstUs = -1;
            checkStartUs = -1;
            if (!captured) reference.clear();
            if (splice != null) splice.seek();
        }

        ByteBuffer choose(Format input, ByteBuffer data, long us) {
            if (cancelled || failure != null || !data.hasRemaining() || us < 0) return null;
            if (input.channelCount != channels || input.sampleRate != rate ||
                    input.pcmEncoding != encoding) {
                failure = "Playback format changed";
                return null;
            }
            if (!captured) {
                if (reference.position() == 0) startUs = us;
                ByteBuffer part = data.duplicate();
                part.limit(part.position() + Math.min(reference.remaining(), data.remaining()));
                reference.put(part);
                if (!reference.hasRemaining()) {
                    reference.flip();
                    captured = true;
                }
            }
            PcmSplice active = splice;
            if (active == null) return null;
            ByteBuffer next = active.replace(data, us);
            if (next != null) {
                rejected = 0;
                if (firstUs < 0) firstUs = us;
                return next;
            }
            if (checkStartUs < 0) checkStartUs = us;
            if (++rejected >= 12 || firstUs >= 0 || us - checkStartUs > 1000000)
                failure = "Could not maintain sample alignment";
            return null;
        }
    }
}
