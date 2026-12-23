package com.soulstream.audio;

import java.io.IOException;
import java.nio.ByteBuffer;

/**
 * Narrow finite single-track, non-laced WebM parser for explicit positive
 * DiscardPadding on the FINAL BlockGroup only. No guessed/sample-count trim.
 * Unsupported EBML structures fail closed. RFC 9559: DiscardPadding in ns.
 */
final class WebmOpusTail {
    private static final long SEGMENT=0x18538067L, CLUSTER=0x1f43b675L;
    private static final long SIMPLE=0xa3, GROUP=0xa0, BLOCK=0xa1, PADDING=0x75a2;
    private final ByteBuffer data;
    private int pos, elements, blocks, track=-1;
    private long tailNs;
    private boolean segment;
    private WebmOpusTail(ByteBuffer bytes) { data=bytes.slice(); }

    static int paddingFrames(ByteBuffer bytes,int rate) throws IOException {
        if (bytes.remaining()<=0 || bytes.remaining()>8*1024*1024 || rate!=48000)
            throw invalid();
        WebmOpusTail parser=new WebmOpusTail(bytes);
        parser.root();
        if (!parser.segment || parser.blocks==0 || parser.tailNs<=0 ||
            parser.tailNs>120_000_000L || (parser.tailNs*rate)%1_000_000_000L!=0)
            throw invalid();
        return (int)(parser.tailNs*rate/1_000_000_000L);
    }

    // Exact metadata-accounted frame count. 1ms covers duration reported in
    // milliseconds and WebM timecode rounding; no generic packet tolerance.
    // A decoder may already consume the explicit end padding: do not trim twice.
    static long endFrames(long decoded,long expected,int padded,int rate) throws IOException {
        long rounding=Math.max(1,rate/1000);
        if (decoded<=0 || expected<=0 || padded<=2*rounding || padded>rate*120/1000)
            throw invalid();
        boolean consumed=Math.abs(decoded-expected)<=rounding;
        boolean retained=decoded>padded && Math.abs(decoded-padded-expected)<=rounding;
        if (consumed==retained) throw invalid();
        return retained?decoded-padded:decoded;
    }

    private static IOException invalid() { return new IOException("Explicit WebM Opus end padding could not be verified"); }
    private int octet(int end) throws IOException {
        if (pos>=end) throw invalid();
        return data.get(pos++)&255;
    }
    private long vint(int end,boolean id) throws IOException {
        int first=octet(end), mask=128, len=1;
        while ((first&mask)==0 && len<=8) { mask>>=1; len++; }
        if (len>8 || (id && len>4)) throw invalid();
        long value=id?first:first&(mask-1);
        for(int i=1;i<len;i++) value=(value<<8)|octet(end);
        if(!id && value==((1L<<(len*7))-1)) throw invalid(); // unknown length
        return value;
    }
    private static final class Element {
        final long id;
        final int end;
        Element(long id,int end) { this.id=id; this.end=end; }
    }
    private Element next(int end) throws IOException {
        if(++elements>200000) throw invalid();
        long id=vint(end,true), length=vint(end,false);
        if(length>end-pos) throw invalid();
        return new Element(id,pos+(int)length);
    }
    private void root() throws IOException {
        int end=data.limit();
        boolean header=false;
        while(pos<end) {
            Element e=next(end);
            if(e.id==0x1a45dfa3L) {
                if(header||segment) throw invalid(); header=true;
            } else if(e.id==SEGMENT) {
                if(!header||segment) throw invalid();
                segment=true; segment(e.end);
            }
            pos=e.end;
        }
    }
    private void segment(int end) throws IOException {
        while(pos<end) {
            Element e=next(end);
            if(e.id==CLUSTER) cluster(e.end);
            pos=e.end;
        }
    }
    private void cluster(int end) throws IOException {
        while(pos<end) {
            Element e=next(end);
            if(e.id==SIMPLE) block(e.end);
            else if(e.id==GROUP) group(e.end);
            pos=e.end;
        }
    }
    private void block(int end) throws IOException {
        // Any subsequent packet after a positive padding declaration is unsupported.
        if(tailNs!=0) throw invalid();
        long t=vint(end,false);
        if(t<=0||t>Integer.MAX_VALUE||end-pos<4) throw invalid();
        if(track==-1) track=(int)t;
        else if(track!=t) throw invalid();
        octet(end); octet(end); // signed relative block timecode
        int flags=octet(end);
        if((flags&6)!=0) throw invalid(); // only non-laced packets
        if(pos>=end) throw invalid();
        blocks++;
    }
    private void group(int end) throws IOException {
        boolean seenBlock=false,seenPadding=false;
        long padding=0;
        while(pos<end) {
            Element e=next(end);
            if(e.id==BLOCK) {
                if(seenBlock) throw invalid();
                block(e.end); seenBlock=true;
            } else if(e.id==PADDING) {
                if(seenPadding || e.end-pos<1 || e.end-pos>8) throw invalid();
                seenPadding=true;
                padding=(byte)octet(e.end);
                while(pos<e.end) padding=(padding<<8)|octet(e.end);
                if(padding<=0 || padding>120_000_000L) throw invalid();
            }
            pos=e.end;
        }
        if(!seenBlock) throw invalid();
        if(seenPadding) tailNs=padding;
    }
}
