package com.esmairo.vpnclient;

/**
 * JNI boundary for the official WireGuard for Android userspace engine.
 *
 * The AAR supplies libwg-go.so. The small esmairo_wireguard library resolves
 * its public C ABI dynamically, which lets ESMAIRO-V own the VpnService and its
 * foreground/blackhole lifecycle instead of using GoBackend's private service.
 */
public final class WireGuardNative {
    static {
        System.loadLibrary("wg-go");
        System.loadLibrary("esmairo_wireguard");
    }

    private WireGuardNative() { }

    public static native int turnOn(String interfaceName, int tunFd, String settings);
    public static native void turnOff(int handle);
    public static native int getSocketV4(int handle);
    public static native int getSocketV6(int handle);
    public static native String getConfig(int handle);
    public static native String version();
}
