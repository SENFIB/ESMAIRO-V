package com.esmairo.vpnclient

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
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
    private val connectivityManager =
        activity.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
    private var pendingStart: (() -> Unit)? = null
    private var activeConfig: Config? = null
    private var networkCallback: ConnectivityManager.NetworkCallback? = null
    private val underlyingNetworks = mutableSetOf<Network>()
    private var waitingForNetwork = false
    private var recoveryTimeout: Runnable? = null
    private var restartAttempts = 0
    private var autoReconnect = true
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
            if (newState != Tunnel.State.DOWN) return
            handler.post {
                if (!intentionalDisconnect && currentProfileId != null) {
                    val recoverable = connected || restartAttempts > 0
                    if (autoReconnect && recoverable) {
                        beginRestart("The WireGuard tunnel stopped unexpectedly.")
                    } else {
                        failAndStop(
                            if (recoverable) "SERVER_UNAVAILABLE" else "TUNNEL_INITIALIZATION_FAILED",
                            "android_wireguard",
                            if (recoverable) {
                                "The WireGuard tunnel stopped and automatic reconnect is disabled."
                            } else {
                                "The WireGuard tunnel stopped before a current-attempt handshake completed."
                            },
                        )
                    }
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
        clearNetworkMonitor()
        activeConfig = null
        currentProfileId = profileId
        currentProfileName = name
        currentMode = mode
        previousRx = 0
        previousTx = 0
        previousStatsAt = 0
        restartAttempts = 0
        autoReconnect = settings["autoReconnect"] as? Boolean ?: true
        waitingForNetwork = false
        clearRecoveryTimeout()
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
                    activeConfig = config
                    restartAttempts = 0
                    clearRecoveryTimeout()
                    if (!registerNetworkMonitor()) return@post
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
                    WireGuardReconnectPolicy.handshakeBelongsToAttempt(
                        statistics.peer(key)?.latestHandshakeEpochMillis() ?: 0L,
                        attemptStartedEpochMillis,
                    )
                }
                handler.post {
                    if (token != generation || currentProfileId != profileId) return@post
                    StatsStreamHandler.emit(rx, tx, rxSpeed, txSpeed)
                    if (!connected && handshake) {
                        connected = true
                        restartAttempts = 0
                        clearRecoveryTimeout()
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

    private fun registerNetworkMonitor(): Boolean {
        if (networkCallback != null) return true
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                handler.post {
                    underlyingNetworks.add(network)
                    if (waitingForNetwork && currentProfileId != null && !intentionalDisconnect) {
                        waitingForNetwork = false
                        beginRestart("An underlying network became available again.")
                    }
                }
            }

            override fun onLost(network: Network) {
                handler.post {
                    underlyingNetworks.remove(network)
                    if (underlyingNetworks.isNotEmpty() ||
                        currentProfileId == null ||
                        intentionalDisconnect
                    ) return@post
                    val recoverable = connected || restartAttempts > 0
                    if (!recoverable || !autoReconnect) {
                        failAndStop(
                            if (recoverable) "SERVER_UNAVAILABLE" else "TUNNEL_INITIALIZATION_FAILED",
                            "android_wireguard_network",
                            if (recoverable) {
                                "The underlying network was lost and automatic reconnect is disabled."
                            } else {
                                "The underlying network was lost before a current-attempt handshake completed."
                            },
                        )
                        return@post
                    }
                    waitingForNetwork = true
                    connected = false
                    generation++ // Cancel the active statistics/handshake poll.
                    emit("reconnecting", protocol = "wireguard")
                    scheduleRecoveryTimeout(
                        "No usable underlying network returned within 45 seconds.",
                    )
                }
            }
        }
        networkCallback = callback
        val request = NetworkRequest.Builder()
            .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
            .build()
        return try {
            connectivityManager.registerNetworkCallback(request, callback)
            true
        } catch (error: RuntimeException) {
            networkCallback = null
            underlyingNetworks.clear()
            failAndStop(
                "TUNNEL_INITIALIZATION_FAILED",
                "android_wireguard_network",
                "The underlying-network monitor could not be registered: ${safeMessage(error)}",
            )
            false
        }
    }

    private fun beginRestart(reason: String) {
        val config = activeConfig
        val profileId = currentProfileId
        if (config == null || profileId == null || waitingForNetwork || intentionalDisconnect) return
        restartAttempts++
        if (!WireGuardReconnectPolicy.shouldRestart(restartAttempts)) {
            failAndStop(
                "SERVER_UNAVAILABLE",
                "android_wireguard_reconnect",
                "WireGuard recovery exhausted after ${WireGuardReconnectPolicy.MAX_RESTART_ATTEMPTS} attempts: $reason",
            )
            return
        }
        connected = false
        intentionalDisconnect = true
        generation++
        val token = generation
        emit("reconnecting", protocol = "wireguard")
        scheduleRecoveryTimeout("The WireGuard tunnel did not recover within 45 seconds.")
        handler.postDelayed(
            { restartTunnel(token, profileId, config, reason) },
            WireGuardReconnectPolicy.restartDelayMillis(restartAttempts),
        )
    }

    private fun restartTunnel(token: Int, profileId: String, config: Config, reason: String) {
        if (token != generation || currentProfileId != profileId || waitingForNetwork) return
        attemptStartedEpochMillis = System.currentTimeMillis() / 1_000L * 1_000L
        executor.execute {
            val failure = runCatching {
                backend.setState(tunnel, Tunnel.State.DOWN, null)
                backend.setState(tunnel, Tunnel.State.UP, config)
            }.exceptionOrNull()
            handler.post {
                if (token != generation || currentProfileId != profileId) return@post
                intentionalDisconnect = false
                if (failure != null) {
                    beginRestart("$reason ${safeMessage(failure)}")
                    return@post
                }
                previousRx = 0
                previousTx = 0
                previousStatsAt = 0
                monitorStartedAt = SystemClock.elapsedRealtime()
                // Keep the externally visible state at `reconnecting` until a
                // fresh handshake proves recovery. `establishingTunnel` is an
                // initial-connect state and would violate the shared lifecycle.
                poll(token, profileId)
            }
        }
    }

    private fun scheduleRecoveryTimeout(message: String) {
        if (recoveryTimeout != null) return
        recoveryTimeout = Runnable {
            recoveryTimeout = null
            if (currentProfileId != null && !connected) {
                failAndStop(
                    "CONNECTION_TIMEOUT",
                    "android_wireguard_reconnect",
                    message,
                )
            }
        }.also {
            handler.postDelayed(it, WireGuardReconnectPolicy.RECOVERY_TIMEOUT_MS)
        }
    }

    private fun clearRecoveryTimeout() {
        recoveryTimeout?.let(handler::removeCallbacks)
        recoveryTimeout = null
    }

    private fun clearNetworkMonitor() {
        networkCallback?.let { callback ->
            runCatching { connectivityManager.unregisterNetworkCallback(callback) }
        }
        networkCallback = null
        underlyingNetworks.clear()
        waitingForNetwork = false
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
        clearRecoveryTimeout()
        clearNetworkMonitor()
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
                activeConfig = null
                currentProfileId = null
                currentProfileName = null
                attemptStartedEpochMillis = 0
                restartAttempts = 0
                clearRecoveryTimeout()
                clearNetworkMonitor()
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
        val configuredAddresses = safeLine(value("addresses"), "Interface addresses")
        val publicKey = safeLine(value("publicKey"), "Peer public key")
        val endpoint = safeLine(value("endpoint"), "Endpoint")
        val allowedIps = safeLine(value("allowedIPs"), "Allowed IPs")
        val safePrivateKey = safeLine(privateKey.trim(), "Private key")
        if (configuredAddresses.isBlank() || publicKey.isBlank() || endpoint.isBlank() || allowedIps.isBlank()) {
            throw IllegalArgumentException("WireGuard addresses, peer key, endpoint, and allowed IPs are required.")
        }
        val defaultRoute = if (mode == "split") "direct" else "vpn"
        val effectiveRules = rules.mapNotNull { it as? Map<*, *> }.filter { rule ->
            (rule["enabled"] as? Boolean ?: true) && rule["route"] != defaultRoute
        }
        val effectiveApps = effectiveRules.filter { it["type"] == "app" }.map { rule ->
            safeApplicationId((rule["target"] as? String).orEmpty().trim())
        }.distinct()
        val ipTargets = effectiveRules.filter { it["type"] == "ipRange" }.map { rule ->
            (rule["target"] as? String).orEmpty().trim()
        }
        val ipv4 = settings["ipv4"] as? Boolean ?: true
        val ipv6 = settings["ipv6"] as? Boolean ?: true
        val addresses = WireGuardIpPolicy.filterFamilies(
            configuredAddresses,
            ipv4,
            ipv6,
        )
        val routedByPolicy = if (ipTargets.isEmpty()) {
            allowedIps
        } else {
            WireGuardIpPolicy.effectiveAllowedIps(allowedIps, ipTargets, mode)
        }
        val routedAllowedIps = WireGuardIpPolicy.filterFamilies(
            routedByPolicy,
            ipv4,
            ipv6,
        )
        val dnsMode = settings["dnsMode"] as? String ?: "automatic"
        val configuredDns = if (dnsMode == "custom") {
            (settings["customDns"] as? List<*>)
                ?.filterIsInstance<String>()
                ?.joinToString(", ")
                .orEmpty()
        } else {
            value("dns")
        }
        if (dnsMode == "throughVpn" && configuredDns.isBlank()) {
            throw IllegalArgumentException(
                "VPN DNS mode requires at least one WireGuard DNS server.",
            )
        }
        val dns = if (configuredDns.isBlank()) {
            ""
        } else {
            WireGuardIpPolicy.filterFamilies(configuredDns, ipv4, ipv6)
        }
        val protectionRequested =
            (settings["killSwitchMode"] as? String ?: "disabled") != "disabled" ||
                (settings["dnsLeakProtection"] as? Boolean) == true
        if (protectionRequested) {
            require(settings["platformLockdown"] == true && mode == "full") {
                "Android lockdown protection requires an active system lockdown full tunnel."
            }
            require(!ipv4 || WireGuardIpPolicy.coversDefaultRoute(routedAllowedIps, 32)) {
                "Protected IPv4 requires a full-tunnel 0.0.0.0/0 WireGuard route."
            }
            require(!ipv6 || WireGuardIpPolicy.coversDefaultRoute(routedAllowedIps, 128)) {
                "Protected IPv6 requires a full-tunnel ::/0 WireGuard route."
            }
            if ((settings["dnsLeakProtection"] as? Boolean) == true) {
                require(dns.isNotBlank()) {
                    "DNS leak protection requires an in-tunnel DNS server."
                }
            }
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
            appendLine("AllowedIPs = $routedAllowedIps")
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
        clearRecoveryTimeout()
        clearNetworkMonitor()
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
