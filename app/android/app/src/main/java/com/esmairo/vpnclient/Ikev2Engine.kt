package com.esmairo.vpnclient

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import org.strongswan.android.data.VpnProfile
import org.strongswan.android.data.VpnProfileDataSource
import org.strongswan.android.data.VpnProfileSqlDataSource
import org.strongswan.android.data.VpnType
import org.strongswan.android.logic.CharonVpnService
import org.strongswan.android.logic.StrongSwanApplication
import org.strongswan.android.logic.VpnStateService
import java.net.InetAddress
import java.time.Instant
import java.util.UUID

/**
 * Maps the shared route plan to strongSwan's single selected-app set.
 *
 * A split app plan can contain both VPN and direct applications.  In that
 * case SELECTED_APPS_ONLY with only the VPN applications is sufficient: every
 * unselected application, including the direct applications, stays outside
 * the tunnel.  Taking the union would incorrectly allow direct-bypass apps.
 */
internal data class Ikev2ApplicationSelection(
    val handling: VpnProfile.SelectedAppsHandling,
    val apps: Set<String>,
)

internal fun selectIkev2Applications(plan: PlannedConnection): Ikev2ApplicationSelection = when {
    plan.allowedApps.isNotEmpty() -> Ikev2ApplicationSelection(
        VpnProfile.SelectedAppsHandling.SELECTED_APPS_ONLY,
        plan.allowedApps.toSortedSet(),
    )
    plan.disallowedApps.isNotEmpty() -> Ikev2ApplicationSelection(
        VpnProfile.SelectedAppsHandling.SELECTED_APPS_EXCLUDE,
        plan.disallowedApps.toSortedSet(),
    )
    else -> Ikev2ApplicationSelection(
        VpnProfile.SelectedAppsHandling.SELECTED_APPS_DISABLE,
        emptySet(),
    )
}

/**
 * Flutter-facing owner of the real strongSwan Android engine.
 *
 * The strongSwan frontend persists a profile in its own database, starts its
 * Charon VpnService, and reports STATE_CHILD_SA_UP through VpnStateService.
 * This class deliberately does not turn a method-channel response or a started
 * service into Connected: only VpnStateService.State.CONNECTED does that.
 */
object Ikev2Engine {
    private const val TAG = "EsmairoIkev2"
    private const val CONNECT_TIMEOUT_MS = 120_000L
    private const val CLEANUP_TIMEOUT_MS = 5_000L

    @Volatile private var controller: Controller? = null
    @Volatile var lastRequestJson: String? = null
        private set
    @Volatile var lastProtocol: String? = null
        private set
    @Volatile internal var lastSnapshot: Map<String, Any?>? = null

    val isNativeAvailable: Boolean get() = StrongSwanApplication.isNativeAvailable()

    fun isActive(): Boolean = controller?.active == true

    fun stateSnapshot(): Map<String, Any?>? = controller?.snapshot() ?: lastSnapshot

    fun validate(requestJson: String) {
        Ikev2Request.parse(requestJson)
    }

    fun start(context: Context, requestJson: String) {
        val existing = controller
        if (existing?.active == true) {
            emitError("Disconnect the active IKEv2 tunnel before reconnecting")
            return
        }
        if (!isNativeAvailable) {
            emitError("strongSwan native IKEv2 engine is unavailable for this device/ABI")
            return
        }
        val request = try {
            Ikev2Request.parse(requestJson)
        } catch (error: Exception) {
            emitError(error.message ?: "Invalid IKEv2 request")
            return
        }
        lastRequestJson = requestJson
        lastProtocol = "ikev2"
        val next = Controller(context.applicationContext, request)
        controller = next
        next.start()
    }

    fun disconnect() {
        val current = controller ?: run {
            lastSnapshot = disconnectedSnapshot(null, null)
            StateStreamHandler.emit(lastSnapshot!!)
            return
        }
        current.disconnect()
    }

    fun onNetworkChange() {
        controller?.onNetworkChange() ?: Unit
    }

    fun dnsStatus(): Map<String, Any> = controller?.dnsStatus()
        ?: mapOf("status" to "unavailable", "note" to "IKEv2 service is not running")

    private fun emitError(message: String) {
        val snapshot = disconnectedSnapshot(null, message).toMutableMap()
        snapshot["status"] = "error"
        lastSnapshot = snapshot
        StateStreamHandler.emit(snapshot)
    }

    private fun disconnectedSnapshot(name: String?, error: String?): Map<String, Any?> {
        val result = mutableMapOf<String, Any?>(
            "status" to if (error == null) "disconnected" else "error",
            "activeProtocol" to "ikev2",
            "tunnelMode" to "full",
        )
        if (name != null) result["serverName"] = name
        if (error != null) result["errorMessage"] = error
        return result
    }

    private class Ikev2Request(
        val id: String,
        val name: String,
        val server: String,
        val endpoint: Ikev2Endpoint,
        val authType: String,
        val username: String,
        val password: String,
        val psk: String,
        val certificateAlias: String,
        val userCertificateAlias: String,
        val mode: String,
        val ipv4: Boolean,
        val ipv6: Boolean,
        val mtu: Int,
        val dns: List<String>,
        val killSwitch: Boolean,
        val dnsLeakProtection: Boolean,
        val rules: List<NativeRule>,
    ) {
        companion object {
            fun parse(json: String): Ikev2Request {
                val root = JSONObject(json)
                val profile = root.optJSONObject("profile")
                    ?: throw IllegalArgumentException("Missing VPN profile")
                if (profile.optString("vpnType", "") != "ikev2") {
                    throw IllegalArgumentException("Not an IKEv2 request")
                }
                val typed = profile.optJSONObject("ikev2") ?: JSONObject()
                val stored = profile.optJSONObject("protocolSettings") ?: JSONObject()
                fun setting(key: String): String {
                    val value = stored.optString(key, "")
                    return value.ifEmpty { typed.optString(key, "") }
                }
                val secrets = root.optJSONObject("secrets") ?: JSONObject()
                val id = profile.optString("id", "")
                val name = profile.optString("name", "").trim()
                val server = setting("server").ifEmpty { profile.optString("server", "") }.trim()
                if (id.isEmpty() || name.isEmpty() || server.isEmpty()) {
                    throw IllegalArgumentException("IKEv2 profile id, name and server are required")
                }
                if (server.contains(Regex("[\\r\\n\\s]"))) {
                    throw IllegalArgumentException("IKEv2 server contains whitespace or a newline")
                }
                val endpoint = Ikev2EndpointParser.parse(server)
                val authType = setting("authType").ifEmpty { "eap-mschapv2" }.lowercase()
                require(authType in setOf("eap-mschapv2", "eap-gtc", "eap-md5", "psk", "certificate")) {
                    "Unsupported IKEv2 authentication type: $authType"
                }
                val username = profile.optString("username", "").trim()
                    .ifEmpty { setting("eapIdentity") }.trim()
                    .ifEmpty { if (authType == "psk") endpoint.host else "" }
                val password = secrets.optString("password", "")
                val psk = secrets.optString("psk", "").ifEmpty { setting("psk") }
                if (authType.startsWith("eap-") && (username.isEmpty() || password.isEmpty())) {
                    throw IllegalArgumentException("IKEv2 EAP requires a username and password")
                }
                if (authType == "psk" && psk.isEmpty()) {
                    throw IllegalArgumentException("IKEv2 PSK authentication requires a pre-shared key")
                }
                val network = root.optJSONObject("settings") ?: JSONObject()
                val ipv4 = network.optBoolean("ipv4", true)
                val ipv6 = network.optBoolean("ipv6", true)
                require(ipv4 || ipv6) { "At least one IP family must be enabled" }
                val mtu = network.optInt("mtu", 1420)
                // Keep this identical to ANDROID_MIN_MTU/MAX_MTU in the JNI
                // layer and to the value written as global.mtu. The smaller
                // strongSwan profile-UI range is not an Android API limit.
                require(mtu in 576..65535) { "MTU must be between 576 and 65535" }
                val dns = mutableListOf<String>()
                val customDns = network.optJSONArray("customDns") ?: JSONArray()
                for (index in 0 until customDns.length()) {
                    val value = customDns.optString(index, "").trim()
                    if (value.isNotEmpty()) {
                        val address = IpRules.parseNumeric(value)
                        require(address != null) { "Custom DNS servers must be numeric IP addresses: $value" }
                        require((address.address.size == 4 && ipv4) ||
                            (address.address.size == 16 && ipv6)) {
                            "Custom DNS server family is disabled: $value"
                        }
                        // Store the canonical numeric form so strongSwan and
                        // the Java profile parser cannot reinterpret leading
                        // zeroes or alternate IPv6 spellings differently.
                        dns += address.hostAddress
                    }
                }
                val mode = root.optString("mode", "full")
                require(mode in setOf("full", "split")) {
                    "The strongSwan IKEv2 backend supports full and split modes, not bypass mode"
                }
                val rules = mutableListOf<NativeRule>()
                val ruleArray = root.optJSONArray("rules") ?: JSONArray()
                for (index in 0 until ruleArray.length()) {
                    val item = ruleArray.optJSONObject(index) ?: continue
                    rules += NativeRule(
                        type = item.optString("type"),
                        target = item.optString("target"),
                        route = item.optString("route"),
                        priority = item.optInt("priority", 100),
                        enabled = item.optBoolean("enabled", true),
                    )
                }
                // Compile routes before any service is started. This rejects
                // unsupported domain/mixed rules without a partial tunnel.
                val killSwitch = network.optBoolean("killSwitch", false)
                val dnsLeakProtection = network.optBoolean("dnsLeakProtection", false)
                require(!killSwitch && !dnsLeakProtection) {
                    "Kill Switch and DNS leak protection are not implemented by the strongSwan IKEv2 VpnService backend"
                }
                planRoutes(mode, rules, dns, ipv4, ipv6, killSwitch, dnsLeakProtection)
                return Ikev2Request(
                    id = id,
                    name = name,
                    server = server,
                    endpoint = endpoint,
                    authType = authType,
                    username = username,
                    password = password,
                    psk = psk,
                    certificateAlias = setting("certificateAlias"),
                    userCertificateAlias = setting("userCertificateAlias").ifEmpty { setting("certificateAlias") },
                    mode = mode,
                    ipv4 = ipv4,
                    ipv6 = ipv6,
                    mtu = mtu,
                    dns = dns,
                    killSwitch = network.optBoolean("killSwitch", false),
                    dnsLeakProtection = network.optBoolean("dnsLeakProtection", false),
                    rules = rules,
                )
            }

            private fun planRoutes(
                mode: String,
                rules: List<NativeRule>,
                dns: List<String>,
                ipv4: Boolean,
                ipv6: Boolean,
                killSwitch: Boolean,
                dnsLeakProtection: Boolean,
            ) {
                val base = mutableListOf<IpNetwork>()
                if (ipv4) base += IpNetwork(InetAddress.getByAddress(ByteArray(4)), 0)
                if (ipv6) base += IpNetwork(InetAddress.getByAddress(ByteArray(16)), 0)
                val addresses = dns.mapNotNull { IpRules.parseNumeric(it) }
                // RoutePlanner represents direct IP exceptions as the
                // complement of the VPN routes. Keep that plan in the profile's
                // included subnets; do not turn it into remote IKE traffic
                // selectors, which would interfere with server-side narrowing.
                RoutePlanner.plan(
                    mode = mode,
                    baseRoutes = base,
                    rules = rules,
                    dnsServers = addresses,
                    dnsLeakProtection = dnsLeakProtection,
                    ipv4 = ipv4,
                    ipv6 = ipv6,
                    killSwitch = killSwitch,
                    singlePeer = true,
                )
            }
        }
    }

    private class Controller(
        private val context: Context,
        private val request: Ikev2Request,
    ) : VpnStateService.VpnStateListener, ServiceConnection {
        @Volatile var active: Boolean = true
            private set
        private val handler = Handler(Looper.getMainLooper())
        private var stateService: VpnStateService? = null
        private var bound = false
        private var disconnectRequested = false
        private var cancelled = false
        private var connectionRequested = false
        private var terminalError: String? = null
        private var connectedAt: String? = null
        private var lastStatus: String? = null
        private var currentSnapshot: Map<String, Any?>? = null
        private var profileUuid: UUID? = null
        private var profileName: String = request.name
        private var tunnelMode: String = request.mode
        private var dnsConfigured = false
        private var dnsServers: List<String> = emptyList()

        private val timeout = Runnable {
            if (!active || connectedAt != null) return@Runnable
            fail("IKEv2 negotiation timed out before strongSwan confirmed a tunnel")
        }

        /** Do not leave a failed or cancelled controller stuck in active state. */
        private val cleanupTimeout = Runnable {
            if (!active) return@Runnable
            val message = terminalError
                ?: "strongSwan did not confirm shutdown before the cleanup timeout"
            if (terminalError == null) {
                terminalError = message
                connectedAt = null
                emit("error", message)
            }
            requestNativeDisconnect()
            finish()
        }

        fun start() {
            try {
                profileUuid = uuidFor(request.id)
                persistProfile()
                val intent = Intent(context, VpnStateService::class.java)
                bound = context.bindService(intent, this, Context.BIND_AUTO_CREATE)
                if (!bound) {
                    fail("Could not bind to strongSwan VpnStateService")
                    return
                }
                handler.postDelayed(timeout, CONNECT_TIMEOUT_MS)
                emit("connecting")
            } catch (error: Exception) {
                fail(error.message ?: "Could not prepare the strongSwan profile")
            }
        }

        override fun onServiceConnected(name: ComponentName?, binder: IBinder?) {
            val local = binder as? VpnStateService.LocalBinder
            if (!active) {
                // A bind callback can arrive after failure cleanup. Only the
                // current controller may disconnect the shared service: an old
                // callback must never kill a newer attempt.
                if (connectionRequested && Ikev2Engine.controller === this) {
                    requestNativeDisconnect()
                }
                return
            }
            if (local == null) {
                fail("strongSwan returned an invalid state binder")
                return
            }
            stateService = local.service
            if (cancelled || disconnectRequested) {
                runCatching { stateService?.disconnect() }
                handler.postDelayed(cleanupTimeout, CLEANUP_TIMEOUT_MS)
                return
            }
            local.service.registerListener(this)
            try {
                val bundle = Bundle()
                bundle.putString(VpnProfileDataSource.KEY_UUID, profileUuid.toString())
                // The password/PSK is passed only in this in-memory Intent. The
                // database copy is written with a null password by persistProfile.
                bundle.putString(VpnProfileDataSource.KEY_PASSWORD,
                    if (request.authType == "psk") request.psk else request.password)
                connectionRequested = true
                local.service.connect(bundle, true)
            } catch (error: Exception) {
                fail(error.message ?: "Could not start strongSwan Charon")
            }
        }

        override fun onServiceDisconnected(name: ComponentName?) {
            stateService = null
            if (!active) return
            if (terminalError != null) {
                // The error was already emitted; no further state callback can
                // confirm cleanup after the service has disappeared.
                finish()
                return
            }
            fail(if (disconnectRequested) {
                "strongSwan state service disconnected before shutdown completed"
            } else {
                "strongSwan state service disconnected unexpectedly"
            })
        }

        override fun stateChanged() {
            if (!active) return
            val service = stateService ?: return
            val state = service.state
            if (terminalError != null) {
                // Once an error is terminal, a queued CONNECTED or DISABLED
                // callback from the old native connection must not turn it back
                // into a successful connection or erase the error.
                if (state == VpnStateService.State.DISABLED) finish()
                return
            }
            if (disconnectRequested || cancelled) {
                if (state == VpnStateService.State.DISABLED) {
                    handler.removeCallbacks(cleanupTimeout)
                    if (service.errorState != VpnStateService.ErrorState.NO_ERROR) {
                        val detail = service.errorDetail
                        val message = if (!detail.isNullOrBlank()) {
                            "strongSwan IKEv2 error during shutdown: $detail"
                        } else {
                            "strongSwan IKEv2 shutdown failed with ${service.errorState}"
                        }
                        terminalError = message
                        connectedAt = null
                        emit("error", message)
                    } else {
                        emit("disconnected")
                    }
                    finish()
                }
                // In particular, do not accept a stale CONNECTED callback while
                // the requested shutdown is in progress.
                return
            }
            dnsConfigured = service.dnsConfigured
            dnsServers = service.dnsServers
            val error = service.errorState
            when {
                error != VpnStateService.ErrorState.NO_ERROR -> {
                    val detail = service.errorDetail
                    fail(if (!detail.isNullOrBlank()) {
                        "strongSwan IKEv2 error: $detail"
                    } else {
                        "strongSwan IKEv2 authentication/connection error: $error"
                    })
                }
                state == VpnStateService.State.CONNECTED -> {
                    if (connectedAt == null) connectedAt = Instant.now().toString()
                    emit("connected")
                }
                state == VpnStateService.State.CONNECTING -> {
                    if (terminalError == null) emit("connecting")
                }
                state == VpnStateService.State.DISCONNECTING -> {
                    if (terminalError == null) emit("reconnecting")
                }
                state == VpnStateService.State.DISABLED -> {
                    if (lastStatus == "connecting" || lastStatus == "reconnecting") {
                        fail("strongSwan stopped before confirming an IKEv2 tunnel")
                    } else if (lastStatus == "connected") {
                        fail("strongSwan stopped the IKEv2 tunnel unexpectedly")
                    }
                }
            }
        }

        fun disconnect() {
            if (!active) return
            if (terminalError != null) {
                // A user disconnect must not erase an error that has already
                // been reported or turn it into a successful shutdown.
                beginCleanup()
                return
            }
            disconnectRequested = true
            handler.removeCallbacks(timeout)
            val service = stateService
            if (service == null) {
                cancelled = true
                if (connectionRequested) {
                    // The binder disappeared after native startup. Do not
                    // claim a confirmed clean disconnect without asking the
                    // Charon service to close its TUN device as well.
                    val message = "strongSwan state service became unavailable during disconnect"
                    terminalError = message
                    connectedAt = null
                    requestNativeDisconnect()
                    emit("error", message)
                } else {
                    // No native connection has been started while the binder
                    // is still pending, so this is a real cancellation point.
                    emit("disconnected")
                }
                finish()
                return
            }
            try {
                service.disconnect()
                handler.postDelayed(cleanupTimeout, CLEANUP_TIMEOUT_MS)
            } catch (error: Exception) {
                fail(error.message ?: "Could not disconnect strongSwan")
            }
        }

        fun onNetworkChange() {
            // strongSwan's native kernel-netlink/MOBIKE path owns network-change
            // handling. Do not manufacture a reconnect or a Connected event.
            stateChanged()
        }

        fun dnsStatus(): Map<String, Any> {
            val service = stateService
            val configured = service?.dnsConfigured ?: dnsConfigured
            val servers = service?.dnsServers ?: dnsServers
            val status = when {
                terminalError != null || lastStatus == "error" -> "error"
                !active || lastStatus == "disconnected" -> "disconnected"
                connectedAt == null -> "connecting"
                configured && servers.isNotEmpty() -> "configured"
                else -> "not-configured"
            }
            val note = if (configured && servers.isNotEmpty()) {
                "VpnService.Builder accepted these DNS servers; live resolver verification is not performed"
            } else {
                "No DNS server was confirmed by VpnService.Builder; system or server-provided DNS may be used"
            }
            return mapOf(
                "status" to status,
                "servers" to servers,
                "note" to note,
            )
        }

        fun snapshot(): Map<String, Any?> = currentSnapshot
            ?: mapOf("status" to "connecting", "serverName" to profileName,
                "activeProtocol" to "ikev2", "tunnelMode" to tunnelMode)

        private fun persistProfile() {
            val uuid = profileUuid!!
            val strongProfile = VpnProfile()
            strongProfile.setUUID(uuid)
            strongProfile.setName(request.name)
            strongProfile.setGateway(request.endpoint.host)
            // Leave the standard port unset so strongSwan can use NAT-T/4500.
            strongProfile.setPort(if (request.endpoint.port == 500) null else request.endpoint.port)
            strongProfile.setVpnType(if (request.authType == "certificate") {
                VpnType.IKEV2_CERT
            } else {
                VpnType.IKEV2_EAP
            })
            strongProfile.setUsername(if (request.authType == "certificate") null else request.username)
            strongProfile.setPassword(null)
            strongProfile.setCertificateAlias(request.certificateAlias.takeIf { it.isNotEmpty() })
            strongProfile.setUserCertificateAlias(request.userCertificateAlias.takeIf { it.isNotEmpty() })
            strongProfile.setMTU(request.mtu)
            strongProfile.setNATKeepAlive(20)
            strongProfile.setDnsServers(request.dns.joinToString(" ").takeIf { it.isNotEmpty() })
            val plan = planForProfile()
            strongProfile.setIncludedSubnets(plan.routes.joinToString(" ") { it.toString() }.takeIf { it.isNotEmpty() })
            strongProfile.setExcludedSubnets(null)
            strongProfile.setSplitTunneling(0)
            var flags = 0
            // IPv6 transport is required for an IPv6 tunnel as well as for an
            // IPv6 IKE endpoint; it is not inferred from the hostname syntax.
            if (request.ipv6) flags = flags or VpnProfile.FLAGS_IPv6_TRANSPORT
            if (request.authType == "psk") flags = flags or VpnProfile.FLAGS_PSK
            if (request.mode == "split") {
                if (request.ipv4) flags = flags or VpnProfile.FLAGS_ALLOW_IPV4_DIRECT
                if (request.ipv6) flags = flags or VpnProfile.FLAGS_ALLOW_IPV6_DIRECT
            }
            strongProfile.setFlags(flags)
            applyApplicationRules(strongProfile, plan)

            val source = VpnProfileSqlDataSource()
            source.open()
            try {
                val old = source.getVpnProfile(uuid)
                if (old == null) {
                    source.insertProfile(strongProfile)
                } else {
                    source.updateVpnProfile(strongProfile)
                }
            } finally {
                source.close()
            }
        }

        private fun planForProfile() = RoutePlanner.plan(
            mode = request.mode,
            baseRoutes = buildList {
                if (request.ipv4) add(IpNetwork(InetAddress.getByAddress(ByteArray(4)), 0))
                if (request.ipv6) add(IpNetwork(InetAddress.getByAddress(ByteArray(16)), 0))
            },
            rules = request.rules,
            dnsServers = request.dns.mapNotNull { IpRules.parseNumeric(it) },
            dnsLeakProtection = request.dnsLeakProtection,
            ipv4 = request.ipv4,
            ipv6 = request.ipv6,
            killSwitch = request.killSwitch,
            singlePeer = true,
        )

        private fun applyApplicationRules(profile: VpnProfile, plan: PlannedConnection) {
            val selection = selectIkev2Applications(plan)
            profile.setSelectedAppsHandling(selection.handling)
            if (selection.apps.isNotEmpty()) {
                profile.setSelectedApps(selection.apps.toSortedSet())
            }
        }

        private fun emit(status: String, error: String? = null) {
            val map = mutableMapOf<String, Any?>(
                "status" to status,
                "serverName" to profileName,
                "activeProtocol" to "ikev2",
                "tunnelMode" to tunnelMode,
            )
            if (connectedAt != null) map["connectedAt"] = connectedAt
            if (error != null) map["errorMessage"] = error
            currentSnapshot = map
            lastSnapshot = map
            lastStatus = status
            StateStreamHandler.emit(map)
        }

        private fun fail(message: String) {
            if (!active || terminalError != null) return
            terminalError = message
            connectedAt = null
            disconnectRequested = true
            handler.removeCallbacks(timeout)
            emit("error", message)
            beginCleanup()
        }

        /** Stop Charon and release the binding even when startup failed early. */
        private fun beginCleanup() {
            val service = stateService
            if (service == null) {
                requestNativeDisconnect()
                finish()
                return
            }
            try {
                service.disconnect()
                // A broken service must not leave active=true forever and
                // prevent the next connection attempt.
                handler.postDelayed(cleanupTimeout, CLEANUP_TIMEOUT_MS)
            } catch (error: Exception) {
                Log.w(TAG, "Could not disconnect strongSwan during cleanup", error)
                requestNativeDisconnect()
                finish()
            }
        }

        private fun requestNativeDisconnect() {
            if (!connectionRequested || Ikev2Engine.controller !== this) return
            try {
                val intent = Intent(context, CharonVpnService::class.java)
                intent.action = CharonVpnService.DISCONNECT_ACTION
                context.startService(intent)
            } catch (error: Exception) {
                Log.w(TAG, "Could not request native strongSwan shutdown", error)
            }
        }

        private fun finish() {
            active = false
            cancelled = true
            handler.removeCallbacks(timeout)
            handler.removeCallbacks(cleanupTimeout)
            runCatching { stateService?.unregisterListener(this) }
            stateService = null
            if (bound) {
                runCatching { context.unbindService(this) }
                bound = false
            }
        }

        private fun uuidFor(value: String): UUID = try {
            UUID.fromString(value)
        } catch (_: IllegalArgumentException) {
            UUID.nameUUIDFromBytes(("esmairo-v:ikev2:" + value).toByteArray())
        }
    }
}
