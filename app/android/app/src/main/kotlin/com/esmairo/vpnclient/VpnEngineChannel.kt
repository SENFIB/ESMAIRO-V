package com.esmairo.vpnclient

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.VpnService
import android.os.Handler
import android.os.Looper
import com.wireguard.android.backend.GoBackend
import com.wireguard.android.backend.Tunnel
import com.wireguard.config.Config
import com.wireguard.config.Interface
import com.wireguard.config.Peer
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/** Android bridge for WireGuard and the embedded L2TP/IPsec backend. */
class VpnEngineChannel(private val activity: Activity) : MethodChannel.MethodCallHandler {
    companion object { const val VPN_REQUEST_CODE = 1001 }
    private var pending: Pair<() -> Unit, MethodChannel.Result>? = null
    private val backend = WireGuardBackend.get(activity.applicationContext)

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "connect" -> {
                if (pending != null) { result.error("BUSY", "VPN permission request already pending", null); return }
                try {
                    fun required(key: String): String = call.argument<String>(key)?.trim()?.takeIf { it.isNotEmpty() }
                        ?: throw IllegalArgumentException("Missing $key")
                    val addresses = required("addresses")
                    val allowed = required("allowedIPs")
                    // Until split rules and leak protection are implemented, require both defaults.
                    val cidrs = allowed.split(",").map { it.trim() }.toSet()
                    require("0.0.0.0/0" in cidrs && "::/0" in cidrs) { "Full tunnel requires both 0.0.0.0/0 and ::/0 in Allowed IPs" }
                    val iface = Interface.Builder().parsePrivateKey(required("privateKey"))
                        .parseAddresses(addresses).parseMtu((call.argument<Int>("mtu") ?: 1420).toString())
                    val dns = call.argument<String>("dns")?.trim().orEmpty()
                    if (dns.isNotEmpty()) iface.parseDnsServers(dns)
                    val peer = Peer.Builder().parsePublicKey(required("publicKey"))
                        .parseEndpoint(required("endpoint")).parseAllowedIPs(allowed)
                        .parsePersistentKeepalive((call.argument<Int>("keepalive") ?: 25).toString())
                    val config = Config.Builder().setInterface(iface.build()).addPeer(peer.build()).build()
                    val consent = VpnService.prepare(activity)
                    if (consent != null) {
                        pending = ({ backend.connect(config, result) }) to result
                        activity.startActivityForResult(consent, VPN_REQUEST_CODE)
                    } else backend.connect(config, result)
                } catch (e: Exception) {
                    // Config parsers can include key material in error details: do not echo exceptions.
                    result.error("CONFIG", "Invalid WireGuard configuration. Check the address, keys, endpoint and routes.", null)
                }
            }
            "connectVpnGate" -> {
                if (pending != null || VpnGateL2tpService.active) {
                    result.error("BUSY", "A VPN connection is already starting", null); return
                }
                val server = call.argument<String>("server") ?: ""
                val octets = server.split(".")
                if (octets.size != 4 || octets.any { it.isEmpty() || it.any { c -> !c.isDigit() } ||
                        (it.toIntOrNull() ?: -1) !in 0..255 }) {
                    result.error("CONFIG", "Invalid IPv4 server", null); return
                }
                val start = {
                    try {
                        VpnGateL2tpService.requestedServer = server
                        VpnGateL2tpService.active = true
                        activity.startForegroundService(Intent(activity, VpnGateL2tpService::class.java))
                        result.success(null)
                    } catch (_: Exception) {
                        VpnGateL2tpService.active = false
                        VpnGateL2tpService.requestedServer = null
                        result.error("START_FAILED", "Unable to start VPN service", null)
                    }
                }
                val consent = VpnService.prepare(activity)
                if (consent != null) {
                    pending = start to result
                    activity.startActivityForResult(consent, VPN_REQUEST_CODE)
                } else start()
            }
            "disconnect" -> {
                pending?.second?.error("CANCELLED", "Connection cancelled", null)
                pending = null
                if (VpnGateL2tpService.active) {
                    activity.stopService(Intent(activity, VpnGateL2tpService::class.java))
                    result.success(null)
                } else backend.disconnect(result)
            }
            "reconnectLast" -> result.error("UNSUPPORTED", "Automatic reconnect is not implemented", null)
            "listApps" -> result.success(listInstalledApps(activity))
            "getRouteTable" -> result.success("Unavailable")
            "getDnsStatus" -> result.success(mapOf("status" to "unavailable"))
            "simulateNetworkChange" -> result.error("UNSUPPORTED", "Network change handling is not implemented", null)
            else -> result.notImplemented()
        }
    }

    fun onVpnConsent(granted: Boolean) {
        val request = pending ?: return
        pending = null
        if (granted) request.first()
        else request.second.error("DENIED", "VPN permission was denied", null)
    }

    private fun listInstalledApps(context: Context): List<Map<String, String>> {
        val pm = context.packageManager
        val launcher = Intent(Intent.ACTION_MAIN, null).apply { addCategory(Intent.CATEGORY_LAUNCHER) }
        return pm.queryIntentActivities(launcher, 0).map { it.activityInfo.applicationInfo }
            .distinctBy { it.packageName }.map {
                mapOf("name" to pm.getApplicationLabel(it).toString(), "package" to it.packageName, "path" to it.sourceDir)
            }
    }
}

/** Owns one backend for the lifetime of the app process. All backend calls are serialized. */
private class WireGuardBackend(context: Context) {
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private val backend = GoBackend(context)
    private var running = false
    private var connected = false
    private var startedAt = 0L
    private val tunnel = object : Tunnel {
        override fun getName() = "ESMAIRO"
        override fun onStateChange(newState: Tunnel.State) {
            if (newState == Tunnel.State.DOWN) {
                worker.execute {
                    running = false
                    connected = false
                    emit("disconnected")
                }
            }
        }
    }

    fun connect(config: Config, result: MethodChannel.Result) {
        worker.execute {
            try {
                if (running) throw IllegalStateException("Tunnel already running")
                startedAt = System.currentTimeMillis()
                backend.setState(tunnel, Tunnel.State.UP, config)
                running = true
                connected = false
                emit("connecting", "Tunnel started. Open a website to initiate a handshake.")
                main.post { result.success(null) }
                poll()
            } catch (_: Exception) {
                emit("error", "WireGuard could not start. Check permission and configuration.")
                main.post { result.error("START_FAILED", "WireGuard could not start. Check permission and configuration.", null) }
            }
        }
    }

    private fun poll() {
        main.postDelayed({
            worker.execute {
                if (!running) return@execute
                try {
                    val stats = backend.getStatistics(tunnel)
                    val handshake = stats.peers().any { (stats.peer(it)?.latestHandshakeEpochMillis() ?: 0L) >= startedAt }
                    if (handshake && !connected) {
                        connected = true
                        emit("connected")
                    }
                    main.post { StatsStreamHandler.emit(mapOf("rxTotalBytes" to stats.totalRx(), "txTotalBytes" to stats.totalTx())) }
                } catch (_: Exception) { /* no secret-bearing exception details in logs */ }
                if (running) poll()
            }
        }, 3000)
    }

    fun disconnect(result: MethodChannel.Result) {
        worker.execute {
            try {
                running = false
                connected = false
                backend.setState(tunnel, Tunnel.State.DOWN, null)
                emit("disconnected")
                main.post { result.success(null) }
            } catch (_: Exception) {
                main.post { result.error("STOP_FAILED", "Unable to stop WireGuard tunnel", null) }
            }
        }
    }

    private fun emit(status: String, message: String? = null) {
        main.post { StateStreamHandler.emit(mapOf("status" to status, "activeProtocol" to "wireguard", "errorMessage" to message, "tunnelMode" to "full")) }
    }

    companion object {
        @Volatile private var instance: WireGuardBackend? = null
        fun get(context: Context): WireGuardBackend = instance ?: synchronized(this) {
            instance ?: WireGuardBackend(context).also { instance = it }
        }
    }
}

object StateStreamHandler : EventChannel.StreamHandler {
    private var sink: EventChannel.EventSink? = null
    private var latest: Map<String, Any?> = mapOf("status" to "disconnected")
    override fun onListen(args: Any?, events: EventChannel.EventSink?) { sink = events; events?.success(latest) }
    override fun onCancel(args: Any?) { sink = null }
    fun emit(map: Map<String, Any?>) { latest = map; sink?.success(map) }
}
object StatsStreamHandler : EventChannel.StreamHandler {
    private var sink: EventChannel.EventSink? = null
    override fun onListen(args: Any?, events: EventChannel.EventSink?) { sink = events }
    override fun onCancel(args: Any?) { sink = null }
    fun emit(map: Map<String, Any?>) { sink?.success(map) }
}
