package com.esmairo.vpnclient

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Ikev2VpnProfile
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.VpnManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import java.time.Instant

/** Genuine Android platform IKEv2 backend (API 30+).
 *
 * It deliberately supports only full-tunnel IKEv2. Android's PlatformVpnProfile
 * does not expose VpnService per-app allow/disallow lists or arbitrary route/DNS
 * controls. Requests for those features are rejected before provisioning.
 */
class PlatformIkev2Engine(private val activity: Activity) {
    private val vpnManager: VpnManager?
        get() = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            activity.getSystemService(VpnManager::class.java)
        } else null
    private val connectivityManager =
        activity.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
    private val handler = Handler(Looper.getMainLooper())
    private val ownership = activity.getSharedPreferences(OWNERSHIP_STORE, Context.MODE_PRIVATE)
    private var callback: ConnectivityManager.NetworkCallback? = null
    private var timeout: Runnable? = null
    private var stateProbe: Runnable? = null
    private var preexistingVpnNetworks: Set<Network> = emptySet()
    private var verifiedNetwork: Network? = null
    private var pendingStart: (() -> Unit)? = null
    private var currentProfileId: String? = null
    private var currentProfileName: String? = null
    private var currentMode: String = "full"
    private var autoReconnect = true
    private var startedProvisionedProfile = false
    private var connectedAt: String? = null

    init {
        restoreOwnedProfile()
    }

    fun supported(): Boolean = Build.VERSION.SDK_INT >= Build.VERSION_CODES.R

    fun ownsProvisionedProfile(): Boolean = startedProvisionedProfile

    private fun provisionedProfileState(): Int? {
        if (Build.VERSION.SDK_INT < PlatformIkev2StatePolicy.MIN_PROFILE_STATE_API) return null
        return runCatching { vpnManager?.provisionedVpnProfileState?.state }.getOrNull()
    }

    private fun restoreOwnedProfile() {
        if (!supported() || !ownership.getBoolean("active", false)) return
        val id = ownership.getString("profileId", null).orEmpty()
        if (id.isBlank()) {
            ownership.edit().clear().commit()
            return
        }
        val platformState = provisionedProfileState()
        if (!PlatformIkev2StatePolicy.shouldRestoreOwnership(Build.VERSION.SDK_INT, platformState)) {
            val restoredName = ownership.getString("profileName", "").orEmpty()
            val restoredMode = ownership.getString("mode", "full") ?: "full"
            clearOwnership()
            if (PlatformIkev2StatePolicy.isTerminalFailure(Build.VERSION.SDK_INT, platformState)) {
                emit(
                    "failed",
                    id,
                    restoredName,
                    protocol = "ikev2",
                    mode = restoredMode,
                    errorCode = "SERVER_UNAVAILABLE",
                    errorComponent = "android_vpn_manager_state",
                    errorMessage = "Android reports that the restored IKEv2 profile failed.",
                )
            } else {
                emit("disconnected")
            }
            return
        }
        currentProfileId = id
        currentProfileName = ownership.getString("profileName", "").orEmpty()
        currentMode = ownership.getString("mode", "full") ?: "full"
        autoReconnect = ownership.getBoolean("autoReconnect", true)
        connectedAt = ownership.getString("connectedAt", null)
        startedProvisionedProfile = true
        val vpnNetwork = connectivityManager.allNetworks.firstOrNull { network ->
            connectivityManager.getNetworkCapabilities(network)
                ?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true
        }
        emit(
            "reconnecting",
            id,
            currentProfileName,
            protocol = "ikev2",
            mode = currentMode,
            connectedAt = connectedAt,
        )
        watchForVpnNetwork(id, currentProfileName.orEmpty(), rejectPreexisting = false)
        if (vpnNetwork != null) {
            verifyCandidateNetwork(
                vpnNetwork,
                id,
                currentProfileName.orEmpty(),
                rejectPreexisting = false,
            )
        }
        if (verifiedNetwork == null) {
            scheduleVerificationTimeout(
                "The restored platform IKEv2 profile was not confirmed within 45 seconds.",
            )
        }
    }

    private fun persistOwnership() {
        ownership.edit()
            .putBoolean("active", true)
            .putString("profileId", currentProfileId)
            .putString("profileName", currentProfileName)
            .putString("mode", currentMode)
            .putBoolean("autoReconnect", autoReconnect)
            .putString("connectedAt", connectedAt)
            .commit()
    }

    private fun clearOwnership() {
        ownership.edit().clear().commit()
        connectedAt = null
    }

    fun connect(
        profile: Map<*, *>,
        credentials: Map<*, *>,
        mode: String,
        settings: Map<*, *>,
    ) {
        if (!supported()) {
            fail(
                "ENGINE_NOT_AVAILABLE",
                "android_vpn_manager",
                "Android platform IKEv2 requires Android 11 (API 30) or newer.",
            )
            return
        }
        if (mode != "full") {
            fail(
                "UNSUPPORTED_ROUTING_MODE",
                "android_vpn_manager",
                "Platform IKEv2 supports full tunnel only; per-app routing requires a VpnService transport.",
            )
            return
        }
        val protectionRequested =
            (settings["killSwitchMode"] as? String ?: "disabled") != "disabled" ||
                (settings["dnsLeakProtection"] as? Boolean) == true
        if (protectionRequested && settings["platformLockdown"] != true) {
            fail(
                "CAPABILITY_UNAVAILABLE",
                "android_vpn_manager",
                "Android Always-on VPN lockdown is not active for ESMAIRO V.",
            )
            return
        }
        if ((settings["dnsMode"] as? String ?: "automatic") != "automatic") {
            fail(
                "CAPABILITY_UNAVAILABLE",
                "android_vpn_manager",
                "Android platform IKEv2 accepts DNS from the authenticated VPN gateway; custom DNS needs a VpnService transport.",
            )
            return
        }

        val server = (profile["server"] as? String)?.trim().orEmpty()
        val profileId = (profile["id"] as? String).orEmpty()
        val name = (profile["name"] as? String).orEmpty()
        val username = (profile["username"] as? String).orEmpty()
        val password = (credentials["password"] as? String).orEmpty()
        val psk = (credentials["preSharedKey"] as? String).orEmpty()
        val ike = profile["ikev2"] as? Map<*, *>
        val identity = (ike?.get("identity") as? String).orEmpty().ifBlank {
            username.ifBlank { server }
        }
        val authType = (ike?.get("authType") as? String) ?: "eap-mschapv2"

        if (server.isBlank() || profileId.isBlank()) {
            fail("INVALID_PROFILE", "android_vpn_manager", "Server and stable profile ID are required.")
            return
        }

        emit("initializing", profileId, name, protocol = "ikev2", mode = mode)
        try {
            val builder = Ikev2VpnProfile.Builder(server, identity)
                .setBypassable(false)
                .setMetered(false)
                .setMaxMtu((settings["mtu"] as? Number)?.toInt()?.coerceIn(1280, 1500) ?: 1400)
            when (authType) {
                "psk" -> {
                    if (psk.isBlank()) {
                        fail("INVALID_PROFILE", "android_vpn_manager", "IKEv2 PSK is missing from secure storage.")
                        return
                    }
                    builder.setAuthPsk(psk.toByteArray(Charsets.UTF_8))
                }
                "eap-mschapv2" -> {
                    if (username.isBlank() || password.isBlank()) {
                        fail("INVALID_PROFILE", "android_vpn_manager", "IKEv2 username/password is missing from secure storage.")
                        return
                    }
                    // A null CA means the platform validates against the system trust store.
                    builder.setAuthUsernamePassword(username, password, null)
                }
                else -> {
                    fail(
                        "ENGINE_NOT_AVAILABLE",
                        "android_vpn_manager",
                        "Certificate authentication is not integrated with Android KeyChain yet.",
                    )
                    return
                }
            }
            val platformProfile = builder.build()
            clearNetworkWatch()
            pendingStart = null
            currentProfileId = profileId
            currentProfileName = name
            currentMode = mode
            autoReconnect = settings["autoReconnect"] as? Boolean ?: true
            startedProvisionedProfile = false
            val consent = vpnManager!!.provisionVpnProfile(platformProfile)
            pendingStart = { startAndVerify() }
            if (consent != null) {
                emit("waitingForPermission", profileId, name, protocol = "ikev2", mode = mode)
                activity.startActivityForResult(consent, REQUEST_CODE)
            } else {
                startAndVerify()
            }
        } catch (error: SecurityException) {
            fail("PERMISSION_DENIED", "android_vpn_manager", error.message ?: "VPN permission denied.")
        } catch (error: IllegalArgumentException) {
            fail("INVALID_PROFILE", "android_ikev2_profile", error.message ?: "Invalid IKEv2 profile.")
        } catch (error: Exception) {
            fail("TUNNEL_INITIALIZATION_FAILED", "android_vpn_manager", error.message ?: error.javaClass.simpleName)
        }
    }

    fun onPermissionResult(resultCode: Int) {
        val start = pendingStart
        pendingStart = null
        if (resultCode == Activity.RESULT_OK && start != null) {
            start()
        } else {
            fail("PERMISSION_DENIED", "android_vpn_manager", "The VPN provisioning request was denied.")
        }
    }

    private fun startAndVerify() {
        val id = currentProfileId ?: return
        val name = currentProfileName ?: ""
        emit("connecting", id, name, protocol = "ikev2", mode = currentMode)
        emit("establishingTunnel", id, name, protocol = "ikev2", mode = currentMode)
        clearNetworkWatch()
        preexistingVpnNetworks = connectivityManager.allNetworks
            .filter { network ->
                connectivityManager.getNetworkCapabilities(network)
                    ?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true
            }
            .toSet()
        watchForVpnNetwork(id, name, rejectPreexisting = true)
        scheduleVerificationTimeout(
            "No VPN network became available within 45 seconds.",
        )
        try {
            startedProvisionedProfile = true
            persistOwnership()
            if (Build.VERSION.SDK_INT >= PlatformIkev2StatePolicy.MIN_PROFILE_STATE_API) {
                vpnManager!!.startProvisionedVpnProfileSession()
            } else {
                @Suppress("DEPRECATION")
                vpnManager!!.startProvisionedVpnProfile()
            }
        } catch (error: SecurityException) {
            startedProvisionedProfile = false
            clearOwnership()
            fail(
                "PERMISSION_DENIED",
                "android_vpn_manager",
                error.message ?: "VPN start permission denied.",
            )
        } catch (error: Exception) {
            startedProvisionedProfile = false
            clearOwnership()
            fail(
                "TUNNEL_INITIALIZATION_FAILED",
                "android_vpn_manager",
                error.message ?: error.javaClass.simpleName,
            )
        }
    }

    private fun watchForVpnNetwork(
        id: String,
        name: String,
        rejectPreexisting: Boolean,
    ) {
        callback?.let { runCatching { connectivityManager.unregisterNetworkCallback(it) } }
        callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                verifyCandidateNetwork(network, id, name, rejectPreexisting)
            }

            override fun onLost(network: Network) {
                if (network != verifiedNetwork || !startedProvisionedProfile) return
                verifiedNetwork = null
                connectedAt = null
                persistOwnership()
                if (!autoReconnect) {
                    failAndStop(
                        "SERVER_UNAVAILABLE",
                        "android_connectivity",
                        "The platform IKEv2 network was lost and automatic reconnect is disabled.",
                    )
                    return
                }
                emit(
                    "reconnecting",
                    id,
                    name,
                    protocol = "ikev2",
                    mode = currentMode,
                )
                scheduleVerificationTimeout(
                    "The platform IKEv2 VPN did not recover within 45 seconds.",
                )
            }
        }
        connectivityManager.registerNetworkCallback(
            NetworkRequest.Builder()
                .addTransportType(NetworkCapabilities.TRANSPORT_VPN)
                .build(),
            callback!!,
        )
    }

    private fun verifyCandidateNetwork(
        network: Network,
        id: String,
        name: String,
        rejectPreexisting: Boolean,
    ) {
        val caps = connectivityManager.getNetworkCapabilities(network)
        if (!startedProvisionedProfile ||
            network == verifiedNetwork ||
            (rejectPreexisting && network in preexistingVpnNetworks) ||
            caps?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) != true
        ) {
            return
        }

        val platformState = provisionedProfileState()
        if (PlatformIkev2StatePolicy.isTerminalFailure(Build.VERSION.SDK_INT, platformState)) {
            failAndStop(
                "SERVER_UNAVAILABLE",
                "android_vpn_manager_state",
                "Android reported a non-recoverable IKEv2 failure.",
            )
            return
        }
        if (!PlatformIkev2StatePolicy.canConfirmNetwork(Build.VERSION.SDK_INT, platformState)) {
            // A VPN Network callback alone does not identify the provisioning
            // package. On API 33+, corroborate it with this app's
            // VpnProfileState and retry while the platform is connecting.
            stateProbe?.let(handler::removeCallbacks)
            stateProbe = Runnable {
                stateProbe = null
                verifyCandidateNetwork(network, id, name, rejectPreexisting)
            }.also { handler.postDelayed(it, PROFILE_STATE_PROBE_MS) }
            return
        }

        stateProbe?.let(handler::removeCallbacks)
        stateProbe = null
        verifiedNetwork = network
        timeout?.let(handler::removeCallbacks)
        timeout = null
        connectedAt = Instant.now().toString()
        persistOwnership()
        emit(
            "connected",
            id,
            name,
            protocol = "ikev2",
            mode = currentMode,
            connectedAt = connectedAt,
        )
    }

    private fun scheduleVerificationTimeout(message: String) {
        timeout?.let(handler::removeCallbacks)
        timeout = Runnable {
            timeout = null
            failAndStop(
                "CONNECTION_TIMEOUT",
                "android_connectivity",
                message,
            )
        }.also { handler.postDelayed(it, VERIFY_TIMEOUT_MS) }
    }

    fun disconnect() {
        if (currentProfileId == null && pendingStart == null && !startedProvisionedProfile) {
            clearNetworkWatch()
            emit("disconnected")
            return
        }
        emit(
            "disconnecting",
            currentProfileId,
            currentProfileName,
            protocol = "ikev2",
            mode = currentMode,
        )
        clearNetworkWatch()
        pendingStart = null
        if (supported() && startedProvisionedProfile) {
            val stopped = runCatching {
                vpnManager?.stopProvisionedVpnProfile()
            }.isSuccess
            if (!stopped) {
                emit(
                    "failed",
                    currentProfileId,
                    currentProfileName,
                    protocol = "ikev2",
                    mode = currentMode,
                    errorCode = "TUNNEL_INITIALIZATION_FAILED",
                    errorComponent = "android_vpn_manager_cleanup",
                    errorMessage = "The platform IKEv2 profile could not be stopped; cleanup can be retried.",
                )
                return
            }
        }
        startedProvisionedProfile = false
        clearOwnership()
        emit("disconnected")
        currentProfileId = null
        currentProfileName = null
    }

    private fun clearNetworkWatch() {
        timeout?.let(handler::removeCallbacks)
        timeout = null
        stateProbe?.let(handler::removeCallbacks)
        stateProbe = null
        callback?.let { runCatching { connectivityManager.unregisterNetworkCallback(it) } }
        callback = null
        preexistingVpnNetworks = emptySet()
        verifiedNetwork = null
    }

    private fun failAndStop(code: String, component: String, message: String) {
        fail(code, component, message)
        if (!startedProvisionedProfile) return
        val stopped = runCatching {
            vpnManager?.stopProvisionedVpnProfile()
        }.isSuccess
        if (!stopped) {
            emit(
                "failed",
                currentProfileId,
                currentProfileName,
                protocol = "ikev2",
                mode = currentMode,
                errorCode = "TUNNEL_INITIALIZATION_FAILED",
                errorComponent = "android_vpn_manager_cleanup",
                errorMessage = "The failed platform VPN could not be stopped; cleanup can be retried.",
            )
            return
        }
        startedProvisionedProfile = false
        clearOwnership()
    }

    private fun fail(code: String, component: String, message: String) {
        clearNetworkWatch()
        pendingStart = null
        emit(
            "failed",
            currentProfileId,
            currentProfileName,
            protocol = "ikev2",
            mode = currentMode,
            errorCode = code,
            errorComponent = component,
            errorMessage = message,
        )
    }

    private fun emit(
        status: String,
        profileId: String? = null,
        serverName: String? = null,
        protocol: String? = null,
        mode: String? = null,
        connectedAt: String? = null,
        errorCode: String? = null,
        errorComponent: String? = null,
        errorMessage: String? = null,
    ) {
        StateStreamHandler.emit(
            mapOf(
                "status" to status,
                "profileId" to profileId,
                "serverName" to serverName,
                "activeProtocol" to protocol,
                "tunnelMode" to mode,
                "connectedAt" to connectedAt,
                "errorCode" to errorCode,
                "errorComponent" to errorComponent,
                "errorMessage" to errorMessage,
            ),
        )
    }

    companion object {
        const val REQUEST_CODE = 2001
        private const val OWNERSHIP_STORE = "esmairo-native-ikev2-ownership"
        private const val VERIFY_TIMEOUT_MS = 45_000L
        private const val PROFILE_STATE_PROBE_MS = 500L
    }
}
