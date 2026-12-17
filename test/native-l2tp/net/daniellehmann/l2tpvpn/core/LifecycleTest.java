package net.daniellehmann.l2tpvpn.core;

import java.io.IOException;
import java.net.DatagramSocket;
import java.net.InetAddress;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;

/** Portable regression: failure while creating the socket pair must not leak. */
public final class LifecycleTest {
    public static void main(String[] args) throws Exception {
        CountDownLatch failed = new CountDownLatch(1);
        AtomicBoolean connected = new AtomicBoolean(false);
        class FakePlatform implements Platform {
            DatagramSocket first;
            int opens;
            @Override public InetAddress resolve(String host) throws IOException {
                return InetAddress.getByAddress(new byte[] {127, 0, 0, 1});
            }
            @Override public DatagramSocket openSocket() throws IOException {
                if (++opens == 1) return first = new DatagramSocket();
                throw new IOException("probe socket unavailable");
            }
            @Override public Tun establish(TunSettings settings) throws IOException {
                throw new IOException("unexpected tunnel creation");
            }
            @Override public void log(String line) {}
            @Override public void onStatus(Engine.State state, String detail) {
                if (state == Engine.State.CONNECTED) connected.set(true);
                if (detail.contains("cannot reach server")) failed.countDown();
            }
        }
        Config config = new Config();
        config.server = "127.0.0.1";
        config.psk = "test-psk";
        config.username = "test";
        config.password = "test";
        FakePlatform platform = new FakePlatform();
        Engine engine = new Engine(config, platform);
        try {
            engine.start();
            if (!failed.await(5, TimeUnit.SECONDS)) throw new AssertionError("failure not reported");
            if (platform.first == null || !platform.first.isClosed()) throw new AssertionError("UDP socket leaked");
            if (connected.get()) throw new AssertionError("reported connected after socket failure");
        } finally {
            engine.stop();
        }
        System.out.println("PASS failed socket setup releases resources without reporting connected");
    }
}
