package com.soulstream.app;

import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;

/** Bounded streaming APK copy, shared with the offline large-transfer probe. */
public final class AppUpdateTransfer {
    private AppUpdateTransfer() {}

    public interface Progress { void accept(long count); }

    public static final class Oversize extends IOException {}
    public static final class StorageFailure extends IOException {
        StorageFailure(IOException cause) { super(cause); }
    }

    public static long copy(InputStream input, OutputStream output, long total,
            long maxBytes, Progress progress) throws IOException {
        if (total > maxBytes) throw new Oversize();
        long received = 0;
        long reported = 0;
        byte[] buffer = new byte[64 * 1024];
        for (int count; (count = input.read(buffer)) != -1;) {
            if (count == 0) continue;
            received += count;
            if (received > maxBytes) throw new Oversize();
            try {
                output.write(buffer, 0, count);
            } catch (IOException failure) {
                throw new StorageFailure(failure);
            }
            if (received - reported >= 256 * 1024) {
                progress.accept(received);
                reported = received;
            }
        }
        if (received <= 0 || (total >= 0 && received != total))
            throw new IOException("Incomplete download");
        progress.accept(received);
        return received;
    }
}
