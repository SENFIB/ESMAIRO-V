package com.esmairo.vpnclient

import android.app.Activity
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.RemoteException
import de.blinkt.openvpn.api.IOpenVPNAPIService
import de.blinkt.openvpn.api.IOpenVPNStatusCallback
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetSocketAddress
import java.time.Instant
import java.util.concurrent.Executors

/**
 * Genuine OpenVPN adapter for the maintained OpenVPN for Android external API.
 *
 * The GPL engine remains in the separately installed `de.blinkt.openvpn`
 * application. ESMAIRO V ships only the upstream API client files (which their
 * copyright header explicitly exempts from GPLv2) and detects the dependency at
 * runtime. A profile is never advertised as available if that service cannot be
 * resolved.
 */
class OpenVpnExternalEngine(private val activity: Activity) {
    private val handler = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor()
    private val connectivity =
        activity.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager

    private var service: IOpenVPNAPIService? = null
    private var bound = false
    private var generation = 0
    @Volatile
    private var attemptActive = false
    private var permissionGeneration = -1
    // Set only after Binder accepts startVPN. This is the ownership proof
    // required before the external application's global disconnect API is used.
    @Volatile
    private var remoteStartAccepted = false
    private var disconnectRequested = false
    private var engineReportedConnected = false
    private var tunnelVerified = false
    private var verificationNetwork: Network? = null
    private var callbackRegistered = false
    private var statusCallback: IOpenVPNStatusCallback? = null
    private val statusTracker = OpenVpnStatusTracker()
    private var stageTimeout: Runnable? = null
    private var networkCallback: ConnectivityManager.NetworkCallback? = null
    private var candidateNetwork: Network? = null
    private var preexistingVpnNetworks: Set<Network> = emptySet()
    private var pendingInlineConfig: String? = null
    private var currentProfileId: String? = null
    private var currentProfileName: String? = null
    private var currentMode = "full"

    fun isAvailable(): Boolean = runCatching {
        val intent = serviceIntent()
        activity.packageManager.resolveService(intent, 0) != null
    }.getOrDefault(false)

    fun canConnect(): Boolean = OpenVpnAttemptPolicy.canConnect(attemptActive)

    fun connect(
        profile: Map<*, *>,
        credentials: Map<*, *>,
        mode: String,
        settings: Map<*, *>,
    ) {
        // VpnEngineChannel returns INVALID_STATE_TRANSITION for a duplicate
        // request. Never tear down or reset the active attempt here.
        if (!canConnect()) return
        if (!isAvailable()) {
            fail(
                "DEPENDENCY_MISSING",
                "android_openvpn_dependency",
                "OpenVPN for Android (de.blinkt.openvpn) is not installed or its external API is unavailable.",
            )
            return
        }
        if (mode != "full") {
            fail(
                "UNSUPPORTED_ROUTING_MODE",
                "android_openvpn_external",
                "The external OpenVPN adapter currently supports profile-defined full-tunnel routing only.",
            )
            return
        }
        val protectionRequested =
            (settings["killSwitchMode"] as? String ?: "disabled") != "disabled" ||
                settings["dnsLeakProtection"] == true
        if (protectionRequested) {
            fail(
                "CAPABILITY_UNAVAILABLE",
                "android_openvpn_external",
                "ESMAIRO V cannot enforce kill-switch or DNS policy inside a separately installed OpenVPN app.",
            )
            return
        }
        if (settings["platformLockdown"] == true) {
            fail(
                "CAPABILITY_UNAVAILABLE",
                "android_openvpn_external",
                "ESMAIRO V owns Android Always-on VPN lockdown. Disable it before using external OpenVPN.",
            )
            return
        }
        val profileId = (profile["id"] as? String).orEmpty()
        val profileName = (profile["name"] as? String).orEmpty()
        if (profileId.isBlank()) {
            fail("INVALID_PROFILE", "android_openvpn_profile", "A stable profile ID is required.")
            return
        }
        val inline = try {
            OpenVpnConfigBuilder.build(profile, credentials)
        } catch (error: IllegalArgumentException) {
            fail(
                "INVALID_PROFILE",
                "android_openvpn_profile",
                error.message ?: "The OpenVPN profile is invalid.",
            )
            return
        }

        resetStatusCallback()
        resetAttempt(keepService = true)
        generation++
        attemptActive = true
        currentProfileId = profileId
        currentProfileName = profileName
        currentMode = mode
        pendingInlineConfig = inline
        emit("initializing")
        scheduleStageTimeout(
            "OpenVPN for Android did not initialize within 20 seconds.",
            INITIALIZE_TIMEOUT_MS,
        )
        if (service != null) {
            prepareExternalApi()
            return
        }
        bound = try {
            activity.bindService(serviceIntent(), connection, Context.BIND_AUTO_CREATE)
        } catch (error: Exception) {
            fail(
                "ENGINE_NOT_AVAILABLE",
                "android_openvpn_external",
                "The OpenVPN external service could not be started (${error.javaClass.simpleName}).",
            )
            return
        }
        if (!bound) {
            fail(
                "DEPENDENCY_MISSING",
                "android_openvpn_dependency",
                "The OpenVPN for Android external service could not be bound.",
            )
        }
    }

    fun onPermissionResult(requestCode: Int, resultCode: Int) {
        if (!attemptActive || currentProfileId == null ||
            permissionGeneration != generation
        ) return
        permissionGeneration = -1
        if (resultCode != Activity.RESULT_OK) {
            fail(
                "PERMISSION_DENIED",
                "android_openvpn_permission",
                "OpenVPN permission was denied.",
            )
            return
        }
        when (requestCode) {
            API_PERMISSION_REQUEST_CODE -> prepareVpnService()
            VPN_PERMISSION_REQUEST_CODE -> startVpn()
        }
    }

    private fun prepareExternalApi() {
        val remote = service ?: return
        try {
            registerCallback(remote)
            val permission = remote.prepare(activity.packageName)
            if (permission != null) {
                emit("waitingForPermission")
                scheduleStageTimeout(
                    "The OpenVPN external-API permission was not granted within 60 seconds.",
                    PERMISSION_TIMEOUT_MS,
                )
                permissionGeneration = generation
                activity.startActivityForResult(permission, API_PERMISSION_REQUEST_CODE)
            } else {
                prepareVpnService()
            }
        } catch (error: RemoteException) {
            failRemote("OpenVPN external-API preparation failed.")
        } catch (error: SecurityException) {
            fail(
                "PERMISSION_DENIED",
                "android_openvpn_permission",
                "OpenVPN external-API access was denied.",
            )
        } catch (error: RuntimeException) {
            fail(
                "ENGINE_NOT_AVAILABLE",
                "android_openvpn_external",
                "The OpenVPN external-API permission flow could not be started.",
            )
        }
    }

    private fun prepareVpnService() {
        val remote = service ?: run {
            failRemote("OpenVPN service disconnected during permission preparation.")
            return
        }
        try {
            val permission = remote.prepareVPNService()
            if (permission != null) {
                emit("waitingForPermission")
                scheduleStageTimeout(
                    "Android VPN permission for OpenVPN was not granted within 60 seconds.",
                    PERMISSION_TIMEOUT_MS,
                )
                permissionGeneration = generation
                activity.startActivityForResult(permission, VPN_PERMISSION_REQUEST_CODE)
            } else {
                startVpn()
            }
        } catch (error: RemoteException) {
            failRemote("OpenVPN VPN-service preparation failed.")
        } catch (error: SecurityException) {
            fail(
                "PERMISSION_DENIED",
                "android_openvpn_permission",
                "Android VPN permission for OpenVPN was denied.",
            )
        } catch (error: RuntimeException) {
            fail(
                "ENGINE_NOT_AVAILABLE",
                "android_openvpn_external",
                "The OpenVPN VPN permission flow could not be started.",
            )
        }
    }

    private fun startVpn() {
        val remote = service
        val config = pendingInlineConfig
        if (remote == null || config == null) {
            failRemote("OpenVPN was not ready to start the profile.")
            return
        }
        remoteStartAccepted = false
        disconnectRequested = false
        engineReportedConnected = false
        tunnelVerified = false
        verificationNetwork = null
        preexistingVpnNetworks = connectivity.allNetworks.filter { network ->
            connectivity.getNetworkCapabilities(network)
                ?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true
        }.toSet()
        if (!watchForVpnNetwork()) {
            fail(
                "ENGINE_NOT_AVAILABLE",
                "android_openvpn_network_monitor",
                "Android could not monitor the OpenVPN tunnel network; connection verification is unavailable.",
            )
            return
        }
        emit("connecting")
        scheduleStageTimeout(
            "OpenVPN did not complete handshake and tunnel verification within 60 seconds.",
            CONNECT_TIMEOUT_MS,
        )
        try {
            // Mark the start boundary immediately before Binder can produce
            // callbacks. Their epochs let the main-thread queue distinguish
            // replay from live events without losing a fast CONNECTED transition.
            statusTracker.beginAttempt()
            remote.startVPN(config)
            // Binder acceptance, not merely a requested call, proves that this
            // adapter may later request cleanup of the external engine.
            remoteStartAccepted = true
            // Drop the in-process copy as soon as Binder has accepted it.
            pendingInlineConfig = null
        } catch (error: RemoteException) {
            pendingInlineConfig = null
            failRemote("OpenVPN rejected or could not parse the inline profile.")
        } catch (error: SecurityException) {
            pendingInlineConfig = null
            fail(
                "PERMISSION_DENIED",
                "android_openvpn_permission",
                "OpenVPN external-API access was revoked.",
            )
        } catch (error: RuntimeException) {
            pendingInlineConfig = null
            fail(
                "ENGINE_NOT_AVAILABLE",
                "android_openvpn_external",
                "OpenVPN could not start the validated inline profile.",
            )
        }
    }

    private fun handleStatus(
        disposition: OpenVpnStatusDisposition,
        state: String,
        level: String,
    ) {
        when (disposition) {
            OpenVpnStatusDisposition.STALE,
            OpenVpnStatusDisposition.IGNORE -> return
            OpenVpnStatusDisposition.PROFILE_CHANGED -> {
                if (!attemptActive || currentProfileId == null) return
                // The external application now belongs to another profile.
                // Invalidate ownership before failing; never clean that profile up.
                remoteStartAccepted = false
                fail(
                    "SERVER_UNAVAILABLE",
                    "android_openvpn_state",
                    "OpenVPN reported a different profile; ESMAIRO V will not disconnect it.",
                )
                return
            }
            OpenVpnStatusDisposition.ACCEPT -> Unit
        }
        if (!attemptActive || currentProfileId == null || !remoteStartAccepted) return

        // Do not require an earlier connecting callback here. The upstream
        // service can deliver LEVEL_CONNECTED before startVPN returns; the
        // callback epoch and the new-network/DNS proof below provide the attempt
        // boundary and the actual tunnel proof respectively.
        if (disconnectRequested && level != "LEVEL_NOTCONNECTED") return
        when (level) {
            "LEVEL_AUTH_FAILED" -> failAndDisconnect(
                "AUTHENTICATION_FAILED",
                "android_openvpn_auth",
                "OpenVPN authentication failed. Verify the username, password, certificate, and key.",
            )
            "LEVEL_WAITING_FOR_USER_INPUT" -> failAndDisconnect(
                "INVALID_PROFILE",
                "android_openvpn_input",
                "The OpenVPN profile requested interactive input that ESMAIRO V did not silently supply.",
            )
            "LEVEL_CONNECTING_NO_SERVER_REPLY_YET" -> {
                emit("connecting")
                scheduleStageTimeout(
                    "The OpenVPN server did not reply within 45 seconds.",
                    CONNECT_TIMEOUT_MS,
                )
            }
            "LEVEL_CONNECTING_SERVER_REPLIED" -> {
                val establishing = state in setOf(
                    "GET_CONFIG",
                    "ASSIGN_IP",
                    "ADD_ROUTES",
                    "CONNECTED",
                )
                emit(if (establishing) "establishingTunnel" else "authenticating")
                scheduleStageTimeout(
                    "OpenVPN authentication or tunnel setup did not finish within 45 seconds.",
                    CONNECT_TIMEOUT_MS,
                )
            }
            "LEVEL_CONNECTED" -> {
                if (tunnelVerified) return
                val firstConnectedReport = !engineReportedConnected
                engineReportedConnected = true
                val currentStatus = StateStreamHandler.status()
                if (firstConnectedReport && currentStatus != "reconnecting" &&
                    currentStatus != "connected"
                ) {
                    emit("establishingTunnel")
                }
                scheduleStageTimeout(
                    "OpenVPN reported connected, but tunnel traffic was not verified within 20 seconds.",
                    TRAFFIC_TIMEOUT_MS,
                )
                if (candidateNetwork == null) {
                    candidateNetwork = findCandidateVpnNetwork()
                }
                candidateNetwork?.let(::verifyTunnelTraffic)
            }
            "LEVEL_NONETWORK", "LEVEL_VPNPAUSED" -> {
                engineReportedConnected = false
                tunnelVerified = false
                verificationNetwork = null
                emit("reconnecting")
                scheduleStageTimeout(
                    "OpenVPN did not recover after the underlying network changed.",
                    RECOVERY_TIMEOUT_MS,
                )
            }
            "LEVEL_NOTCONNECTED" -> {
                tunnelVerified = false
                verificationNetwork = null
                if (disconnectRequested) {
                    finishDisconnected()
                } else {
                    // The accepted attempt is already over. Do not call the
                    // application-wide disconnect API: another profile may now
                    // own the external engine.
                    remoteStartAccepted = false
                    fail(
                        "SERVER_UNAVAILABLE",
                        "android_openvpn_state",
                        "OpenVPN stopped before a verified tunnel remained available.",
                    )
                }
            }
            "LEVEL_START" -> emit("connecting")
        }
    }

    private fun findCandidateVpnNetwork(): Network? = runCatching {
        connectivity.allNetworks.firstOrNull { network ->
            network !in preexistingVpnNetworks &&
                connectivity.getNetworkCapabilities(network)
                    ?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true
        }
    }.getOrNull()

    private fun watchForVpnNetwork(): Boolean {
        clearNetworkWatch()
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                handler.post {
                    if (!attemptActive || disconnectRequested) return@post
                    val capabilities = connectivity.getNetworkCapabilities(network)
                    if (network in preexistingVpnNetworks ||
                        capabilities?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) != true
                    ) return@post
                    candidateNetwork = network
                    if (engineReportedConnected) verifyTunnelTraffic(network)
                }
            }

            override fun onLost(network: Network) {
                handler.post {
                    if (!attemptActive || candidateNetwork != network ||
                        disconnectRequested
                    ) return@post
                    candidateNetwork = null
                    engineReportedConnected = false
                    tunnelVerified = false
                    verificationNetwork = null
                    emit("reconnecting")
                    scheduleStageTimeout(
                        "The verified OpenVPN network was lost and did not recover.",
                        RECOVERY_TIMEOUT_MS,
                    )
                }
            }
        }
        networkCallback = callback
        return try {
            connectivity.registerNetworkCallback(
                NetworkRequest.Builder()
                    .addTransportType(NetworkCapabilities.TRANSPORT_VPN)
                    .build(),
                callback,
            )
            true
        } catch (_: RuntimeException) {
            clearNetworkWatch()
            false
        }
    }

    private fun verifyTunnelTraffic(network: Network) {
        if (tunnelVerified || verificationNetwork == network) return
        verificationNetwork = network
        val token = generation
        executor.execute {
            val verified = runCatching { dnsProbe(network) }.getOrDefault(false)
            handler.post {
                if (verificationNetwork == network) verificationNetwork = null
                if (token != generation || network != candidateNetwork ||
                    !engineReportedConnected || disconnectRequested || tunnelVerified
                ) return@post
                if (!verified) {
                    failAndDisconnect(
                        "TUNNEL_INITIALIZATION_FAILED",
                        "android_openvpn_traffic_verification",
                        "OpenVPN created a VPN network, but a DNS packet could not traverse that network.",
                    )
                    return@post
                }
                tunnelVerified = true
                cancelStageTimeout()
                emit("connected", connectedAt = Instant.now().toString())
            }
        }
    }

    private fun dnsProbe(network: Network): Boolean {
        val dns = connectivity.getLinkProperties(network)?.dnsServers?.firstOrNull()
            ?: return false
        val queryId = (System.nanoTime() and 0xffff).toInt()
        val query = byteArrayOf(
            (queryId shr 8).toByte(), queryId.toByte(),
            0x01, 0x00, // recursion desired
            0x00, 0x01, // one question
            0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
            0x00, // root name
            0x00, 0x02, // NS
            0x00, 0x01, // IN
        )
        val socket = DatagramSocket()
        try {
            socket.soTimeout = DNS_PROBE_TIMEOUT_MS
            // bindSocket returns void and throws IOException on failure;
            // verifyTunnelTraffic converts that exception to a failed probe.
            network.bindSocket(socket)
            socket.send(
                DatagramPacket(query, query.size, InetSocketAddress(dns, 53)),
            )
            val response = ByteArray(512)
            val packet = DatagramPacket(response, response.size)
            socket.receive(packet)
            if (packet.length < 12 || packet.address != dns || packet.port != 53) {
                return false
            }
            val responseId = ((response[0].toInt() and 0xff) shl 8) or
                (response[1].toInt() and 0xff)
            return responseId == queryId &&
                ((response[2].toInt() and 0x80) != 0)
        } finally {
            socket.close()
        }
    }

    fun disconnect() {
        if (currentProfileId == null) {
            emit("disconnected")
            return
        }
        if (!attemptActive) {
            // A terminal or pre-start failure does not own a remote session.
            finishDisconnected()
            return
        }
        if (disconnectRequested) return
        val remote = service
        val shouldDisconnect = OpenVpnAttemptPolicy.shouldDisconnectRemote(
            attemptActive = attemptActive,
            remoteStartAccepted = remoteStartAccepted,
            disconnectRequested = disconnectRequested,
        )
        disconnectRequested = true
        generation++
        permissionGeneration = -1
        cancelStageTimeout()
        emit("disconnecting")
        if (remote == null || !shouldDisconnect) {
            // Binding/permission failures never authorized a global disconnect.
            finishDisconnected()
            return
        }
        try {
            remote.disconnect()
            scheduleStageTimeout(
                "OpenVPN did not confirm disconnection within 15 seconds.",
                DISCONNECT_TIMEOUT_MS,
            )
        } catch (_: RemoteException) {
            finishDisconnected()
        } catch (_: RuntimeException) {
            finishDisconnected()
        }
    }

    fun close() {
        if (currentProfileId != null) disconnect()
        resetAttempt(keepService = false)
        executor.shutdown()
    }

    private fun failAndDisconnect(code: String, component: String, message: String) {
        fail(code, component, message)
    }

    private fun failRemote(message: String) = fail(
        "ENGINE_NOT_AVAILABLE",
        "android_openvpn_external",
        message,
    )

    private fun fail(code: String, component: String, message: String) {
        val disconnectRemote = service != null &&
            OpenVpnAttemptPolicy.shouldDisconnectRemote(
                attemptActive = attemptActive,
                remoteStartAccepted = remoteStartAccepted,
                disconnectRequested = disconnectRequested,
            )
        generation++
        attemptActive = false
        permissionGeneration = -1
        tunnelVerified = false
        verificationNetwork = null
        cancelStageTimeout()
        clearNetworkWatch()
        pendingInlineConfig = null
        remoteStartAccepted = false
        if (disconnectRemote) runCatching { service?.disconnect() }
        emit(
            "failed",
            errorCode = code,
            errorComponent = component,
            errorMessage = message,
        )
    }

    private fun finishDisconnected() {
        attemptActive = false
        permissionGeneration = -1
        resetAttempt(keepService = true)
        emit("disconnected")
        currentProfileId = null
        currentProfileName = null
    }

    private fun resetAttempt(keepService: Boolean) {
        attemptActive = false
        permissionGeneration = -1
        cancelStageTimeout()
        clearNetworkWatch()
        pendingInlineConfig = null
        remoteStartAccepted = false
        disconnectRequested = false
        engineReportedConnected = false
        tunnelVerified = false
        verificationNetwork = null
        statusTracker.clearAttempt()
        candidateNetwork = null
        preexistingVpnNetworks = emptySet()
        if (!keepService) unbind()
    }

    private fun resetStatusCallback() {
        val callback = statusCallback
        if (callbackRegistered && callback != null) {
            runCatching { service?.unregisterStatusCallback(callback) }
        }
        callbackRegistered = false
        statusCallback = null
        statusTracker.reset()
    }

    private fun registerCallback(remote: IOpenVPNAPIService) {
        if (callbackRegistered) return
        val registration = statusTracker.newRegistration()
        val callback = object : IOpenVPNStatusCallback.Stub() {
            override fun newStatus(
                uuid: String?,
                state: String?,
                message: String?,
                level: String?,
            ) {
                // Capture the epoch on the Binder thread. The runnable may not
                // run until after startVPN has returned and ownership is known.
                val callbackEpoch = statusTracker.currentEpoch()
                handler.post {
                    if (!statusTracker.isCurrent(registration)) return@post
                    val disposition = statusTracker.status(
                        registration = registration,
                        uuid = uuid,
                        attemptAccepted = attemptActive && remoteStartAccepted,
                        callbackEpoch = callbackEpoch,
                    )
                    handleStatus(disposition, state.orEmpty(), level.orEmpty())
                }
            }
        }
        statusCallback = callback
        try {
            remote.registerStatusCallback(callback)
            callbackRegistered = true
        } catch (error: Exception) {
            if (statusCallback === callback) {
                statusCallback = null
                statusTracker.invalidate()
            }
            throw error
        }
    }

    private fun unbind() {
        val callback = statusCallback
        if (callbackRegistered && callback != null) {
            runCatching { service?.unregisterStatusCallback(callback) }
        }
        callbackRegistered = false
        statusCallback = null
        statusTracker.invalidate()
        service = null
        if (bound) runCatching { activity.unbindService(connection) }
        bound = false
    }

    private fun clearNetworkWatch() {
        networkCallback?.let { callback ->
            runCatching { connectivity.unregisterNetworkCallback(callback) }
        }
        networkCallback = null
        candidateNetwork = null
    }

    private fun scheduleStageTimeout(message: String, delayMillis: Long) {
        cancelStageTimeout()
        val token = generation
        stageTimeout = Runnable {
            stageTimeout = null
            if (token == generation && currentProfileId != null) {
                failAndDisconnect("CONNECTION_TIMEOUT", "android_openvpn_timeout", message)
            }
        }.also { handler.postDelayed(it, delayMillis) }
    }

    private fun cancelStageTimeout() {
        stageTimeout?.let(handler::removeCallbacks)
        stageTimeout = null
    }

    private fun emit(
        status: String,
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
                "activeProtocol" to if (status == "disconnected") null else "openvpn",
                "tunnelMode" to if (status == "disconnected") null else currentMode,
                "connectedAt" to connectedAt,
                "errorCode" to errorCode,
                "errorComponent" to errorComponent,
                "errorMessage" to errorMessage,
            ),
        )
    }

    private fun serviceIntent() = Intent(IOpenVPNAPIService::class.java.name).apply {
        setPackage(OPENVPN_PACKAGE)
    }

    private val connection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, binder: IBinder?) {
            service = IOpenVPNAPIService.Stub.asInterface(binder)
            if (attemptActive && currentProfileId != null && !disconnectRequested) {
                prepareExternalApi()
            }
        }

        override fun onServiceDisconnected(name: ComponentName?) {
            service = null
            callbackRegistered = false
            statusCallback = null
            statusTracker.invalidate()
            if (attemptActive && currentProfileId != null && !disconnectRequested) {
                failRemote("The OpenVPN for Android service stopped unexpectedly.")
            }
        }
    }

    companion object {
        const val API_PERMISSION_REQUEST_CODE = 2003
        const val VPN_PERMISSION_REQUEST_CODE = 2004
        private const val OPENVPN_PACKAGE = "de.blinkt.openvpn"
        private const val INITIALIZE_TIMEOUT_MS = 20_000L
        private const val PERMISSION_TIMEOUT_MS = 60_000L
        private const val CONNECT_TIMEOUT_MS = 45_000L
        private const val TRAFFIC_TIMEOUT_MS = 20_000L
        private const val RECOVERY_TIMEOUT_MS = 45_000L
        private const val DISCONNECT_TIMEOUT_MS = 15_000L
        private const val DNS_PROBE_TIMEOUT_MS = 5_000
    }
}
