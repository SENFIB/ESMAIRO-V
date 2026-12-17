package net.daniellehmann.l2tpvpn.windows;

import java.io.IOException;
import java.nio.file.Path;
import java.util.Objects;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.locks.ReentrantReadWriteLock;
import net.daniellehmann.l2tpvpn.core.Platform;

/** Windows packet I/O bridge only: no routing, DNS, firewall or VPN lifecycle. */
public final class WindowsTun implements Platform.Tun {
    private final ReentrantReadWriteLock lifetime = new ReentrantReadWriteLock();
    private final AtomicBoolean closing = new AtomicBoolean();
    private long handle;

    /** Load a trusted, absolute path; the caller is responsible for installation security. */
    public static void loadBridge(Path library) {
        if (!library.isAbsolute()) throw new IllegalArgumentException("Absolute bridge path required");
        System.load(library.toString());
    }

    public WindowsTun(Path wintunDll, String adapterName) throws IOException {
        Objects.requireNonNull(wintunDll);
        Objects.requireNonNull(adapterName);
        if (!wintunDll.isAbsolute()) throw new IllegalArgumentException("Absolute Wintun path required");
        handle = nativeOpen(wintunDll.toString(), adapterName);
        if (handle == 0) throw new IOException("Could not create Wintun adapter");
    }

    @Override public int read(byte[] buffer, int offset, int length) throws IOException {
        Objects.checkFromIndexSize(offset, length, buffer.length);
        if (length == 0) throw new IllegalArgumentException("Empty packet buffer");
        if (closing.get()) return -1;
        lifetime.readLock().lock();
        try {
            if (closing.get()) return -1;
            return nativeRead(handle, buffer, offset, length);
        } finally { lifetime.readLock().unlock(); }
    }

    @Override public void write(byte[] buffer, int offset, int length) throws IOException {
        Objects.checkFromIndexSize(offset, length, buffer.length);
        if (length == 0 || length > 65535) throw new IllegalArgumentException("Invalid packet length");
        if (closing.get()) throw new IOException("Tunnel is closed");
        lifetime.readLock().lock();
        try {
            if (closing.get()) throw new IOException("Tunnel is closed");
            nativeWrite(handle, buffer, offset, length);
        } finally { lifetime.readLock().unlock(); }
    }

    @Override public void close() {
        if (!closing.compareAndSet(false, true)) return;
        // Wake nativeRead before waiting for the exclusive lifetime lock.
        nativeStop(handle);
        lifetime.writeLock().lock();
        try { nativeDestroy(handle); handle = 0; }
        finally { lifetime.writeLock().unlock(); }
    }

    private static native long nativeOpen(String path, String name) throws IOException;
    private static native int nativeRead(long handle, byte[] buffer, int offset, int length) throws IOException;
    private static native void nativeWrite(long handle, byte[] buffer, int offset, int length) throws IOException;
    private static native void nativeStop(long handle);
    private static native void nativeDestroy(long handle);
}
