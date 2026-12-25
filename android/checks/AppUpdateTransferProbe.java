import com.soulstream.app.AppUpdateTransfer;
import java.io.InputStream;
import java.io.OutputStream;
import java.io.IOException;

public final class AppUpdateTransferProbe {
    static final long SIZE = 130482636L;
    static final long CAP = 300L * 1024 * 1024;
    static void check(boolean value) { if (!value) throw new AssertionError(); }

    static InputStream source(long size) {
        return new InputStream() {
            long remaining = size;
            public int read() { if (remaining == 0) return -1; remaining--; return 0; }
            public int read(byte[] buffer, int offset, int length) {
                if (remaining == 0) return -1;
                int count = (int)Math.min(remaining, length);
                remaining -= count;
                return count;
            }
        };
    }
    public static void main(String[] args) throws Exception {
        long[] written = {0}, last = {0}, reports = {0};
        OutputStream sink = new OutputStream() {
            public void write(int value) { written[0]++; }
            public void write(byte[] bytes, int offset, int length) {
                check(bytes.length <= 64 * 1024);
                written[0] += length;
            }
        };
        check(AppUpdateTransfer.copy(source(SIZE), sink, SIZE, CAP, count -> {
            check(count >= last[0] && count <= SIZE);
            reports[0]++;
            last[0] = count;
        }) == SIZE);
        check(written[0] == SIZE && last[0] == SIZE && reports[0] > 400);
        try {
            AppUpdateTransfer.copy(source(101), sink, 102, CAP, ignored -> {});
            throw new AssertionError("truncated transfer accepted");
        } catch (IOException expected) {}
        try {
            AppUpdateTransfer.copy(source(101), sink, -1, 100, ignored -> {});
            throw new AssertionError("oversized transfer accepted");
        } catch (AppUpdateTransfer.Oversize expected) {}
        try {
            AppUpdateTransfer.copy(source(5), new OutputStream() {
                public void write(int value) throws IOException { throw new IOException("disk full"); }
            }, 5, CAP, count -> {});
            throw new AssertionError("storage failure accepted");
        } catch (AppUpdateTransfer.StorageFailure expected) {}
        System.out.println("AppUpdateTransferProbe passed (130482636 synthetic bytes, truncation, size cap, storage failure)");
    }
}
