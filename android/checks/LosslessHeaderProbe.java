package com.soulstream.audio;

import java.io.File;
import java.io.RandomAccessFile;
import java.io.IOException;

public final class LosslessHeaderProbe {
    public static void main(String[] args) throws IOException {
        File tmp = File.createTempFile("soultest", ".bin");
        try (RandomAccessFile f = new RandomAccessFile(tmp, "rw")) {
            f.setLength(42);
            f.writeInt(0x664c6143);
            f.writeInt(34);
            f.seek(18);
            f.writeLong(((long)44100 << 44) | (1L << 41) | (23L << 36));
            LosslessHeader header = LosslessHeader.read(f);
            if (!header.codec.equals("FLAC") || header.bits != 24 ||
                    header.rate != 44100 || header.channels != 2)
                throw new AssertionError("FLAC geometry mismatch");
            f.setLength(36);
            f.seek(0);
            f.writeInt(0x52494646); // RIFF
            f.writeInt(Integer.reverseBytes(28));
            f.writeInt(0x57415645); // WAVE
            f.writeInt(0x666d7420); // fmt
            f.writeInt(Integer.reverseBytes(16));
            f.writeShort(Short.reverseBytes((short)1));
            f.writeShort(Short.reverseBytes((short)2));
            f.writeInt(Integer.reverseBytes(48000));
            f.writeInt(Integer.reverseBytes(288000));
            f.writeShort(Short.reverseBytes((short)6));
            f.writeShort(Short.reverseBytes((short)24));
            header = LosslessHeader.read(f);
            if (!header.codec.equals("WAV") || header.bits != 24 ||
                    header.rate != 48000 || header.channels != 2)
                throw new AssertionError("WAV geometry mismatch");
            f.seek(0);
            f.writeInt(0x4f676753);
            try {
                LosslessHeader.read(f);
                throw new AssertionError("Lossy container accepted");
            } catch (IOException expected) { }
            System.out.println("PASS: verified 24-bit FLAC/WAV headers, rejected lossy container");
        } finally {
            tmp.delete();
        }
    }
}
