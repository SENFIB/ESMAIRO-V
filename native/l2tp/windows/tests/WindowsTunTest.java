import java.nio.file.Path;
import java.util.concurrent.*;
import net.daniellehmann.l2tpvpn.windows.WindowsTun;

/** JNI lifetime and concurrent I/O test using a fake DLL, not a real driver. */
public final class WindowsTunTest {
    public static void main(String[] args) throws Exception {
        WindowsTun.loadBridge(Path.of(args[0]).toAbsolutePath());
        WindowsTun tun = new WindowsTun(Path.of(args[1]).toAbsolutePath(), "test");
        ExecutorService pool = Executors.newFixedThreadPool(2);
        try {
            Future<Integer> read = pool.submit(() -> tun.read(new byte[1500], 0, 1500));
            Thread.sleep(50);
            Future<?> write = pool.submit(() -> {
                tun.write(new byte[] {0, 0x45, 1, 2, 3}, 1, 4);
                return null;
            });
            write.get(3, TimeUnit.SECONDS);
            tun.close();
            if (read.get(3, TimeUnit.SECONDS) != -1) throw new AssertionError("close did not wake read");
            tun.close();
            if (tun.read(new byte[1], 0, 1) != -1) throw new AssertionError("closed read did not return EOF");
            try { tun.write(new byte[1], 0, 1); throw new AssertionError("closed write succeeded"); }
            catch (java.io.IOException expected) { /* expected */ }
        } finally {
            tun.close();
            pool.shutdownNow();
        }
        System.out.println("PASS: JNI bridge packet I/O, close and lifetime");
    }
}
