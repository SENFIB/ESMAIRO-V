package com.esmairo.vpnclient

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import net.daniellehmann.l2tpvpn.core.Config
import net.daniellehmann.l2tpvpn.core.Engine
import net.daniellehmann.l2tpvpn.core.Platform
import java.io.IOException
import java.net.DatagramSocket
import java.net.Inet4Address
import java.net.InetAddress

/** Hosts the Apache-2.0 userspace L2TP/IPsec protocol core. */
class VpnGateL2tpService : VpnService(), Platform {
    private val main = Handler(Looper.getMainLooper())
    private var engine: Engine? = null
    private var config: Config? = null
    private var cm: ConnectivityManager? = null
    @Volatile private var network: Network? = null
    private var networkSeen = false

    companion object {
        @Volatile var requestedServer: String? = null
        @Volatile var active = false
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val server = requestedServer
        requestedServer = null
        if (server == null || engine != null) { active = false; stopSelf(); return START_NOT_STICKY }
        try {
            val channel = NotificationChannel("esmairo_l2tp", "VPN connection", NotificationManager.IMPORTANCE_LOW)
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
            val notification = Notification.Builder(this, "esmairo_l2tp")
                .setSmallIcon(android.R.drawable.ic_lock_lock)
                .setContentTitle("ESMAIRO-V")
                .setContentText("VPN Gate L2TP/IPsec")
                .setOngoing(true).build()
            startForeground(18, notification)
            val c = Config().apply { this.server = server; psk = "vpn"; username = "vpn"; password = "vpn" }
            config = c
            val manager = getSystemService(ConnectivityManager::class.java)
            cm = manager
            val request = NetworkRequest.Builder().addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                .addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN).build()
            manager.registerNetworkCallback(request, callback)
            val next = Engine(c, this)
            engine = next
            next.start()
        } catch (_: Exception) {
            onStatus(Engine.State.FAILED, "Unable to start the Android VPN service")
            stopSelf()
        }
        return START_NOT_STICKY
    }

    private val callback = object : ConnectivityManager.NetworkCallback() {
        override fun onAvailable(n: Network) {
            main.post {
                if (network == n) return@post
                val first = !networkSeen
                networkSeen = true
                network = n
                setUnderlyingNetworks(arrayOf(n))
                if (!first) engine?.onNetworkChanged(true)
            }
        }
        override fun onLost(n: Network) {
            main.post {
                if (network == n) {
                    network = null
                    setUnderlyingNetworks(null)
                    engine?.onNetworkChanged(false)
                }
            }
        }
    }

    override fun resolve(host: String): InetAddress {
        val addresses = network?.getAllByName(host) ?: InetAddress.getAllByName(host)
        return addresses.firstOrNull { it is Inet4Address } ?: throw IOException("No IPv4 address")
    }
    override fun openSocket(): DatagramSocket {
        val socket = DatagramSocket()
        if (!protect(socket)) { socket.close(); throw IOException("Cannot protect socket") }
        return socket
    }
    override fun establish(settings: Platform.TunSettings): Platform.Tun {
        val builder = Builder().setSession("VPN Gate")
            .setMtu(settings.mtu).addAddress(InetAddress.getByAddress(settings.address), 32)
            .addRoute("0.0.0.0", 0).addAddress("fd8a:6c32:7470::1", 128).addRoute("::", 0)
            .setBlocking(false)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) builder.setMetered(false)
        settings.dns.forEach { builder.addDnsServer(InetAddress.getByAddress(it)) }
        network?.let { builder.setUnderlyingNetworks(arrayOf(it)) }
        val fd = builder.establish() ?: throw IOException("Unable to establish VPN interface")
        try { return L2tpTunAdapter.AndroidTun(fd) }
        catch (e: Exception) { fd.close(); throw IOException("Unable to open VPN interface", e) }
    }
    override fun log(line: String) { /* protocol logs can contain sensitive details; do not retain */ }
    override fun onStatus(state: Engine.State, detail: String) {
        val status = when (state) {
            Engine.State.CONNECTED -> "connected"
            Engine.State.CONNECTING -> "connecting"
            Engine.State.RECONNECTING, Engine.State.WAITING_FOR_NETWORK -> "reconnecting"
            Engine.State.DISCONNECTED -> "disconnected"
            Engine.State.FAILED -> "error"
        }
        main.post {
            StateStreamHandler.emit(mapOf("status" to status, "activeProtocol" to "L2TP/IPsec",
                "serverName" to config?.server,
                "errorMessage" to if (status == "error") "VPN Gate connection failed" else null))
            if (state == Engine.State.FAILED) stopSelf()
        }
    }
    override fun onRevoke() { stopSelf(); super.onRevoke() }
    override fun onDestroy() {
        active = false
        requestedServer = null
        cm?.let { try { it.unregisterNetworkCallback(callback) } catch (_: Exception) {} }
        cm = null
        val old = engine
        engine = null
        if (old != null) Thread({ old.stop() }, "l2tp-stop").start()
        else StateStreamHandler.emit(mapOf("status" to "disconnected"))
        stopForeground(STOP_FOREGROUND_REMOVE)
        super.onDestroy()
    }
}
