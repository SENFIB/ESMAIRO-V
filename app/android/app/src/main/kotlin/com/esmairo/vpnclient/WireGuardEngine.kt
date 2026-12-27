package com.esmairo.vpnclient

import android.app.Activity
import android.content.Intent
import android.net.VpnService
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import com.wireguard.android.backend.GoBackend
import com.wireguard.android.backend.Tunnel
import com.wireguard.config.Config
import java.io.ByteArrayInputStream
import java.time.Instant
import java.util.concurrent.Executors

/** Genuine WireGuard userspace transport using WireGuard's official Android library. */
class WireGuardEngine(private val activity: Activity) {
    private val handler = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor()
    private val backend by lazy { GoBackend(activity.applicationContext) }
    private var pendingStart: (() -> Unit)? = null
    private var currentProfileId: String? = null
    private var currentProfileName: String? = null
    private var currentMode = "full"
    private var generation = 0
    private var connected = false
    private var intentionalDisconnect = false
    private var monitorStartedAt = 0L
    private var attemptStartedEpochMillis = 0L
    private var previousRx = 0L
    private var previousTx = 0L
    private var previousStatsAt = 0L

    private val tunnel = object : Tunnel {
        override fun getName(): String = TUNNEL_NAME

        override fun onStateChange(newState: Tunnel.State) {
            if (newState != Tunnel.State.DOWN || intentionalDisconnect || currentProfileId == null) return
            handler.post {
                if (!intentionalDisconnect && currentProfileId != null) {
                    fail(
                        "SERVER_UNAVAILABLE",
                        "android_wireguard",
                        "The WireGuard tunnel stopped unexpectedly.",
                    )
                }
            }
        }
    }

    fun connect(
        profile: Map<*, *>,
        credentials: Map<*, *>,
        rules: List<*>,
        mode: String,
        settings: Map<*, *>,
    ) {
        val profileId = (profile["id"] as? String).orEmpty()
        val name = (profile["name"] as? String).orEmpty()
        val privateKey = (credentials["wireguardPrivateKey"] as? String).orEmpty()
        val wireguard = profile["wireguard"] as? Map<*, *>
        if (profileId.isBlank() || wireguard == null || privateKey.isBlank()) {
            fail(
                "INVALID_PROFILE",
                "android_wireguard",
                "WireGuard profile ID, configuration, and secure private key are required.",
            )
            return
        }
        val configText = try {
            buildConfig(wireguard, privateKey, rules, mode, settings)
        } catch (error: IllegalArgumentException) {
            fail(
                "INVALID_PROFILE",
                "android_wireguard",
                error.message ?: "Invalid WireGuard profile.",
            )
            return
        }

        generation++
        connected = false
        intentionalDisconnect = false
        currentProfileId = profileId
        currentProfileName = name
        currentMode = mode
        previousRx = 0
        previousTx = 0
        previousStatsAt = 0
        emit("initializing", protocol = "wireguard")
        val start = { start(profileId, configText) }
        pendingStart = start
        val consent: Intent? = VpnService.prepare(activity)
        if (consent != null) {
            emit("waitingForPermission", protocol = "wireguard")
            activity.startActivityForResult(consent, REQUEST_CODE)
        } else {
            pendingStart = null
            start()
        }
    }

    fun onPermissionResult(resultCode: Int) {
        val start = pendingStart
        pendingStart = null
        if (resultCode == Activity.RESULT_OK && start != null) {
            start()
        } else {
            fail(
                "PERMISSION_DENIED",
                "android_wireguard",
                "The WireGuard VPN permission request was denied.",
            )
        }
    }

    private fun start(profileId: String, configText: String) {
        val token = generation
        // WireGuard handshake counters can have second-level source precision;
        // round down so a handshake from this start attempt is not rejected.
        attemptStartedEpochMillis = System.currentTimeMillis() / 1_000L * 1_000L
        emit("connecting", protocol = "wireguard")
        executor.execute {
            try {
                val config = ByteArrayInputStream(configText.toByteArray(Charsets.UTF_8)).use {
                    Config.parse(it)
                }
                backend.setState(tunnel, Tunnel.State.UP, config)
                handler.post {
                    if (token != generation || currentProfileId != profileId) return@post
                    emit("establishingTunnel", protocol = "wireguard")
                    monitorStartedAt = SystemClock.elapsedRealtime()
                    poll(token, profileId)
                }
            } catch (error: Throwable) {
                handler.post {
                    if (token == generation) {
                        failAndStop(
                            "TUNNEL_INITIALIZATION_FAILED",
                            "android_wireguard",
                            safeMessage(error),
                        )
                    }
                }
            }
        }
    }

    private fun poll(token: Int, profileId: String) {
        executor.execute {
            try {
                val statistics = backend.getStatistics(tunnel)
                val now = SystemClock.elapsedRealtime()
                val rx = statistics.totalRx()
                val tx = statistics.totalTx()
                val elapsedMs = if (previousStatsAt == 0L) 0L else now - previousStatsAt
                val rxSpeed = if (elapsedMs <= 0) 0.0 else (rx - previousRx).coerceAtLeast(0) * 1000.0 / elapsedMs
                val txSpeed = if (elapsedMs <= 0) 0.0 else (tx - previousTx).coerceAtLeast(0) * 1000.0 / elapsedMs
                previousRx = rx
                previousTx = tx
                previousStatsAt = now
                val handshake = statistics.peers().any { key ->
                    (statistics.peer(key)?.latestHandshakeEpochMillis() ?: 0L) >=
                        attemptStartedEpochMillis
                }
                handler.post {
                    if (token != generation || currentProfileId != profileId) return@post
                    StatsStreamHandler.emit(rx, tx, rxSpeed, txSpeed)
                    if (!connected && handshake) {
                        connected = true
                        emit(
                            "connected",
                            protocol = "wireguard",
                            connectedAt = Instant.now().toString(),
                        )
                    }
                    if (!connected &&
                        SystemClock.elapsedRealtime() - monitorStartedAt >= HANDSHAKE_TIMEOUT_MS
                    ) {
                        failAndStop(
                            "CONNECTION_TIMEOUT",
                            "android_wireguard_handshake",
                            "No WireGuard handshake completed within 45 seconds.",
                        )
                    } else {
                        handler.postDelayed(
                            { poll(token, profileId) },
                            STATS_INTERVAL_MS,
                        )
                    }
                }
            } catch (error: Throwable) {
                handler.post {
                    if (token == generation) {
                        failAndStop(
                            "TUNNEL_INITIALIZATION_FAILED",
                            "android_wireguard_stats",
                            safeMessage(error),
                        )
                    }
                }
            }
        }
    }

    fun disconnect() {
        if (currentProfileId == null && pendingStart == null) {
            emit("disconnected")
            return
        }
        emit("disconnecting", protocol = "wireguard")
        generation++
        val token = generation
        pendingStart = null
        intentionalDisconnect = true
        stopBackend(token, emitDisconnected = true)
    }

    fun close() {
        disconnect()
        executor.shutdown()
    }

    private fun stopBackend(token: Int, emitDisconnected: Boolean = false) {
        executor.execute {
            val stopped = runCatching {
                backend.setState(tunnel, Tunnel.State.DOWN, null)
            }.isSuccess
            handler.post {
                if (token != generation) return@post
                if (!stopped) {
                    connected = false
                    intentionalDisconnect = false
                    emit(
                        "failed",
                        protocol = "wireguard",
                        errorCode = "TUNNEL_INITIALIZATION_FAILED",
                        errorComponent = "android_wireguard_cleanup",
                        errorMessage = "The WireGuard backend could not be stopped; cleanup can be retried.",
                    )
                    return@post
                }
                connected = false
                intentionalDisconnect = false
                currentProfileId = null
                currentProfileName = null
                attemptStartedEpochMillis = 0
                StatsStreamHandler.emit(0, 0, 0.0, 0.0)
                if (emitDisconnected) emit("disconnected")
            }
        }
    }

    private fun buildConfig(
        wireguard: Map<*, *>,
        privateKey: String,
        rules: List<*>,
        mode: String,
        settings: Map<*, *>,
    ): String {
        fun value(name: String): String = (wireguard[name] as? String).orEmpty().trim()
        val addresses = safeLine(value("addresses"), "Interface addresses")
        val publicKey = safeLine(value("publicKey"), "Peer public key")
        val endpoint = safeLine(value("endpoint"), "Endpoint")
        val allowedIps = safeLine(value("allowedIPs"), "Allowed IPs")
        val safePrivateKey = safeLine(privateKey.trim(), "Private key")
        if (addresses.isBlank() || publicKey.isBlank() || endpoint.isBlank() || allowedIps.isBlank()) {
            throw IllegalArgumentException("WireGuard addresses, peer key, endpoint, and allowed IPs are required.")
        }
        val effectiveApps = rules.mapNotNull { it as? Map<*, *> }.filter { rule ->
            val defaultRoute = if (mode == "split") "direct" else "vpn"
            (rule["enabled"] as? Boolean ?: true) &&
                rule["type"] == "app" &&
                rule["route"] != defaultRoute
        }.map { rule ->
            safeApplicationId((rule["target"] as? String).orEmpty().trim())
        }.distinct()
        val dnsMode = settings["dnsMode"] as? String ?: "automatic"
        val dns = if (dnsMode == "custom") {
            (settings["customDns"] as? List<*>)
                ?.filterIsInstance<String>()
                ?.joinToString(", ")
                .orEmpty()
        } else {
            value("dns")
        }
        if (dnsMode == "throughVpn" && dns.isBlank()) {
            throw IllegalArgumentException(
                "VPN DNS mode requires at least one WireGuard DNS server.",
            )
        }
        val mtu = (settings["mtu"] as? Number)?.toInt()?.coerceIn(1280, 1500) ?: 1400
        val keepalive = (wireguard["persistentKeepalive"] as? Number)
            ?.toInt()
            ?.coerceIn(0, 65535)
            ?: 25
        return buildString {
            appendLine("[Interface]")
            appendLine("PrivateKey = $safePrivateKey")
            appendLine("Address = $addresses")
            if (dns.isNotBlank()) appendLine("DNS = ${safeLine(dns, "DNS")}")
            appendLine("MTU = $mtu")
            if (effectiveApps.isNotEmpty()) {
                val key = if (mode == "split") "IncludedApplications" else "ExcludedApplications"
                appendLine("$key = ${effectiveApps.joinToString(", ")}")
            }
            appendLine()
            appendLine("[Peer]")
            appendLine("PublicKey = $publicKey")
            appendLine("Endpoint = $endpoint")
            appendLine("AllowedIPs = $allowedIps")
            if (keepalive > 0) appendLine("PersistentKeepalive = $keepalive")
        }
    }

    private fun safeApplicationId(value: String): String {
        if (!Regex("^[A-Za-z_][A-Za-z0-9_]*(\\.[A-Za-z_][A-Za-z0-9_]*)+$").matches(value)) {
            throw IllegalArgumentException("Application ID is not a valid Android package name.")
        }
        return value
    }

    private fun safeLine(value: String, field: String): String {
        if (value.contains('\n') || value.contains('\r')) {
            throw IllegalArgumentException("$field cannot contain line breaks.")
        }
        return value
    }

    private fun failAndStop(code: String, component: String, message: String) {
        intentionalDisconnect = true
        fail(code, component, message)
        stopBackend(generation)
    }

    private fun fail(code: String, component: String, message: String) {
        generation++
        pendingStart = null
        connected = false
        emit(
            "failed",
            protocol = "wireguard",
            errorCode = code,
            errorComponent = component,
            errorMessage = message,
        )
    }

    private fun emit(
        status: String,
        protocol: String? = null,
        connectedAt: String? = null,
        errorCode: String? = null,
        errorComponent: String? = null,
        errorMessage: String? = null,
    ) {
        StateStreamHandler.emit(
            mapOf(
                "status" to status,
                "profileId" to currentProfileId,
                "serverName" to currentProfileName,
                "activeProtocol" to protocol,
                "tunnelMode" to currentMode,
                "connectedAt" to connectedAt,
                "errorCode" to errorCode,
                "errorComponent" to errorComponent,
                "errorMessage" to errorMessage,
            ),
        )
    }

    private fun safeMessage(error: Throwable): String =
        "WireGuard operation failed (${error.javaClass.simpleName})."

    companion object {
        const val REQUEST_CODE = 2002
        private const val TUNNEL_NAME = "ESMAIRO"
        private const val HANDSHAKE_TIMEOUT_MS = 45_000L
        private const val STATS_INTERVAL_MS = 1_000L
    }
}
