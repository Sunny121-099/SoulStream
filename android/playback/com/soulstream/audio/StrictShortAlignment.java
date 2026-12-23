package com.soulstream.audio;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;

/** Worker-only ambiguity guard, separate from existing PcmSplice. */
final class StrictShortAlignment {
    static Integer uniqueOffset(ByteBuffer decoded, ByteBuffer reference,
            int rate, int channels, long timeUs) {
        if (rate <= 0 || channels < 1 || channels > 2 || timeUs < 0) return null;
        ByteBuffer pcm = decoded.slice().order(ByteOrder.LITTLE_ENDIAN);
        ByteBuffer ref = reference.slice().order(ByteOrder.LITTLE_ENDIAN);
        final int stride = channels * 2;
        int frames = pcm.remaining() / stride;
        int count = ref.remaining() / stride;
        int begin = (int)Math.round(timeUs * rate / 1000000.0);
        if (pcm.remaining() % stride != 0 || ref.remaining() % stride != 0 ||
            count < rate / 5 || begin >= frames) return null;
        int min = Math.max(-rate / 10, -begin);
        int max = Math.min(rate / 10, frames - count - begin);
        if (max < min) return null;
        int step = Math.max(1, count / 256);
        int[] bestOffset = new int[1];
        double[] scores = new double[max - min + 1];
        double best = -1;
        for (int shift = min; shift <= max; shift++) {
            double score = score(pcm, ref, begin + shift, count, channels, step);
            scores[shift - min] = score;
            if (score > best) {
                best = score;
                bestOffset[0] = shift;
            }
        }
        if (best < .95 ||
            score(pcm, ref, begin + bestOffset[0], count, channels, 1) < .95)
            return null;
        // Reject another comparably strong match outside the immediate local
        // peak; broad/periodic audio is not evidence of a unique offset.
        int exclusion = Math.max(2, rate / 500);
        double runner = -1;
        for (int shift = min; shift <= max; shift++) {
            if (Math.abs(shift - bestOffset[0]) > exclusion)
                runner = Math.max(runner, scores[shift - min]);
        }
        if (best - runner < .015) return null;
        return bestOffset[0];
    }

    private static double score(ByteBuffer pcm, ByteBuffer ref, int start,
            int count, int channels, int step) {
        int stride = channels * 2;
        double xx=0, yy=0, xy=0;
        for (int i=0; i<count; i+=step) for (int c=0; c<channels; c++) {
            double x=ref.getShort(i*stride+c*2);
            double y=pcm.getShort((start+i)*stride+c*2);
            xx+=x*x; yy+=y*y; xy+=x*y;
        }
        double floor=100.0*100*channels*count/step;
        if (xx<floor || yy<floor) return -1;
        if (yy/xx<.8 || yy/xx>1.25) return 0;
        return xy/Math.sqrt(xx*yy);
    }
}
