package com.soulstream.audio;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;

/**
 * Experimental same-sample replacement on one original sink.
 * Unwired. Worker must verify two independent, unique alignment references
 * before construction. Caller owns generation, route and seek cancellation.
 * Returning null permanently retires the splice and keeps original PCM.
 */
final class ShortLossySplice {
    private final ByteBuffer pcm;
    private final int rate, channels, stride, offset, frames;
    private final int transitionFrames;
    private final ByteBuffer transition;
    private int rampDone;
    private long nextFrame = -1;
    private volatile boolean retired;

    static ShortLossySplice verified(ByteBuffer decoded, int rate, int channels,
            ByteBuffer first, long firstUs, ByteBuffer second, long secondUs) {
        if (secondUs-firstUs < 1_000_000L) return null;
        Integer a=StrictShortAlignment.uniqueOffset(decoded,first,rate,channels,firstUs);
        Integer b=StrictShortAlignment.uniqueOffset(decoded,second,rate,channels,secondUs);
        if (a == null || b == null || Math.abs(a-b)>1) return null;
        return new ShortLossySplice(decoded,rate,channels,a);
    }

    private ShortLossySplice(ByteBuffer source,int rate,int channels,int offset) {
        pcm=source.slice().order(ByteOrder.LITTLE_ENDIAN);
        this.rate=rate; this.channels=channels; this.offset=offset;
        stride=channels*2; frames=pcm.remaining()/stride;
        transitionFrames=Math.max(1,rate/200); // 5ms, same position only
        // One small buffer for only the first ramp. A replacement buffer's
        // prefix is mixed sample-for-sample; never overlap timelines.
        transition=ByteBuffer.allocateDirect(65536).order(ByteOrder.LITTLE_ENDIAN);
    }

    void cancel() { retired=true; }
    boolean isRetired() { return retired; }
    boolean fullySwitched() { return rampDone >= transitionFrames; }

    private ByteBuffer fail() { retired=true; return null; }

    ByteBuffer replace(ByteBuffer original,long timeUs) {
        if (retired || timeUs<0 || original.remaining()%stride!=0) return fail();
        int count=original.remaining()/stride;
        long start=Math.round(timeUs*rate/1000000.0)+offset;
        if (nextFrame!=-1) {
            if (Math.abs(start-nextFrame)>1) return fail();
            start=nextFrame;
        }
        if (count<=0 || start<0 || start+count>frames) return fail();
        ByteBuffer input=original.slice().order(ByteOrder.LITTLE_ENDIAN);
        ByteBuffer replacement=pcm.duplicate().order(ByteOrder.LITTLE_ENDIAN);
        replacement.position((int)start*stride);
        replacement.limit((int)(start+count)*stride);
        ByteBuffer out=replacement.slice().order(ByteOrder.LITTLE_ENDIAN);
        double xx=0,yy=0,xy=0;
        int samples=count*channels;
        for (int i=0;i<samples;i++) {
            double x=input.getShort(i*2), y=out.getShort(i*2);
            xx+=x*x; yy+=y*y; xy+=x*y;
        }
        double floor=100.0*100*samples;
        if (xx<floor || yy<floor || yy/xx<.8 || yy/xx>1.25 ||
            xy/Math.sqrt(xx*yy)<.9) return fail();
        if (rampDone<transitionFrames) {
            if (out.remaining()>transition.capacity()) return fail();
            transition.clear();
            for (int i=0;i<count;i++) {
                double blend=Math.min(1.0,(rampDone+i)/(double)transitionFrames);
                for (int c=0;c<channels;c++) {
                    int index=(i*channels+c)*2;
                    double mixed=(1-blend)*input.getShort(index)+blend*out.getShort(index);
                    transition.putShort((short)Math.round(mixed));
                }
            }
            transition.flip();
            rampDone+=count;
            // Sink must consume this buffer fully before calling replace
            // again, as required by the existing forwarding sink's pending
            // buffer contract.
            out=transition;
        }
        nextFrame=start+count;
        return out;
    }
}
