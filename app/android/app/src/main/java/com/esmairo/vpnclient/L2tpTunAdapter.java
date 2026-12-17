package com.esmairo.vpnclient;
import android.os.Handler;
import android.os.Looper;
import android.os.ParcelFileDescriptor;
import android.system.ErrnoException;
import android.system.Os;
import android.system.OsConstants;
import android.system.StructPollfd;
import java.io.FileDescriptor;
import java.io.IOException;
import java.io.InterruptedIOException;
import net.daniellehmann.l2tpvpn.core.Platform;
/** Adapted from android-l2tp-client under Apache-2.0; see third_party/l2tp. */
final class L2tpTunAdapter {
    /** TUN fd wrapper: poll() on the fd plus a wake-up pipe so close() never hangs a reader. */
    static final class AndroidTun implements Platform.Tun {
        private final ParcelFileDescriptor pfd;
        private final FileDescriptor fd;
        private final FileDescriptor wakeR, wakeW;
        private volatile boolean closed;

        AndroidTun(ParcelFileDescriptor pfd) throws ErrnoException {
            this.pfd = pfd;
            this.fd = pfd.getFileDescriptor();
            FileDescriptor[] pipe = Os.pipe();
            wakeR = pipe[0];
            wakeW = pipe[1];
        }

        @Override
        public int read(byte[] buf, int off, int len) throws IOException {
            StructPollfd tunPoll = new StructPollfd();
            tunPoll.fd = fd;
            tunPoll.events = (short) OsConstants.POLLIN;
            StructPollfd wakePoll = new StructPollfd();
            wakePoll.fd = wakeR;
            wakePoll.events = (short) OsConstants.POLLIN;
            StructPollfd[] fds = {tunPoll, wakePoll};
            while (!closed) {
                try {
                    int n = Os.read(fd, buf, off, len);
                    if (n > 0) return n;
                } catch (ErrnoException e) {
                    if (e.errno != OsConstants.EAGAIN && e.errno != OsConstants.EINTR) {
                        if (closed) return -1;
                        throw new IOException(e);
                    }
                } catch (InterruptedIOException e) {
                    return -1;
                }
                try {
                    Os.poll(fds, -1);
                } catch (ErrnoException e) {
                    if (e.errno != OsConstants.EINTR) throw new IOException(e);
                }
                if ((wakePoll.revents & OsConstants.POLLIN) != 0 || (tunPoll.revents & OsConstants.POLLNVAL) != 0) {
                    return -1;
                }
            }
            return -1;
        }

        @Override
        public void write(byte[] buf, int off, int len) throws IOException {
            try {
                Os.write(fd, buf, off, len);
            } catch (ErrnoException e) {
                if (e.errno == OsConstants.EAGAIN) return;  // queue full: drop like a router would
                throw new IOException(e);
            } catch (InterruptedIOException e) {
                // dropped
            }
        }

        @Override
        public void close() {
            if (closed) return;
            closed = true;
            try {
                Os.write(wakeW, new byte[1], 0, 1);
            } catch (ErrnoException | InterruptedIOException ignored) {
                // reader will notice the closed fd instead
            }
            // Let the reader observe the wake-up before the fds disappear.
            new Handler(Looper.getMainLooper()).postDelayed(() -> {
                try {
                    pfd.close();
                } catch (IOException ignored) {
                    // already closed
                }
                try {
                    Os.close(wakeR);
                    Os.close(wakeW);
                } catch (ErrnoException ignored) {
                    // already closed
                }
            }, 500);
        }
    }
}
