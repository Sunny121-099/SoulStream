package com.soulstream.audio;

import java.io.IOException;
import java.io.RandomAccessFile;

/** Read source precision from the container, not a provider's quality label. */
final class LosslessHeader {
    final String codec;
    final int rate, channels, bits;
    private LosslessHeader(String codec, int rate, int channels, int bits) {
        this.codec = codec;
        this.rate = rate;
        this.channels = channels;
        this.bits = bits;
    }
    static LosslessHeader read(RandomAccessFile file) throws IOException {
        file.seek(0);
        int magic = file.readInt();
        if (magic == 0x664c6143) { // fLaC
            if ((file.readUnsignedByte() & 127) != 0 ||
                    (file.readUnsignedByte() << 16 | file.readUnsignedByte() << 8 |
                        file.readUnsignedByte()) != 34) throw new IOException("Invalid FLAC STREAMINFO");
            file.seek(18);
            long geometry = file.readLong();
            return new LosslessHeader("FLAC", (int)(geometry >>> 44),
                (int)((geometry >>> 41) & 7) + 1, (int)((geometry >>> 36) & 31) + 1);
        }
        if (magic == 0x52494646) { // RIFF
            file.skipBytes(4);
            if (file.readInt() != 0x57415645) throw new IOException("Not WAV audio");
            for (int chunks = 0; chunks < 64 && file.getFilePointer() + 8 <= file.length(); chunks++) {
                int id = file.readInt();
                long size = (Integer.reverseBytes(file.readInt()) & 0xffffffffL);
                long next = file.getFilePointer() + size + (size & 1);
                if (next > file.length()) break;
                if (id == 0x666d7420 && size >= 16) { // fmt
                    int encoding = (Short.reverseBytes(file.readShort()) & 0xffff);
                    int channels = (Short.reverseBytes(file.readShort()) & 0xffff);
                    int rate = Integer.reverseBytes(file.readInt());
                    file.skipBytes(6);
                    int bits = (Short.reverseBytes(file.readShort()) & 0xffff);
                    // Extensible PCM and compressed RIFF need additional validation.
                    if (encoding != 1) break;
                    return new LosslessHeader("WAV", rate, channels, bits);
                }
                file.seek(next);
            }
        }
        throw new IOException("Unsupported or unverifiable lossless container");
    }
}
