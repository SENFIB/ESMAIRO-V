package com.esmairo.vpnclient

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.content.res.Configuration
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.system.OsConstants
import androidx.core.app.NotificationCompat
import com.wireguard.config.Config
import com.wireguard.config.InetAddresses
import org.json.JSONArray
import org.json.JSONObject
import java.io.FileInputStream
import java.net.InetAddress
import java.time.Instant
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit

/**
 * Owns the Android VPN lifecycle and delegates packet encryption/decryption to
 * the official WireGuard for Android userspace engine.
 *
 * The native engine owns one duplicated TUN fd. A second fd is retained as a
 * blackhole: if the engine disappears while Kill Switch is enabled, that fd is
 * drained and discarded instead of closing the interface and leaking traffic.
 */
class EsmairoVpnService : VpnService() {
    private val lifecycleLock = Any()
    private val executor = Executors.newSingleThreadExecutor()
    private val watchdog = Executors.newSingleThreadScheduledExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile private var running = false
    @Volatile private var cleanStop = false
    @Volatile private var engineHandle = -1
    @Volatile private var blackhole: ParcelFileDescriptor? = null
    @Volatile private var drainThread: Thread? = null
    @Volatile private var watchdogTask: ScheduledFuture<*>? = null
    @Volatile private var currentRequest: NativeRequest? = null
    @Volatile private var currentPlan: PlannedConnection? = null
    @Volatile private var connectedAt: String? = null
    @Volatile private var lastError: String? = null
    @Volatile private var connectingStartedMs: Long = 0L
    @Volatile private var dnsServers: List<InetAddress> = emptyList()
    @Volatile private var routes: List<IpNetwork> = emptyList()

    override fun onCreate() {
        super.onCreate()
        instance = this
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null) {
            emitState("error", errorMessage = "VPN service restarted without a connection request")
            stopSelf()
            return START_NOT_STICKY
        }
        val requestJson = intent.getStringExtra(EXTRA_REQUEST_JSON)
            ?: intent.getStringExtra("requestJson")
        val language = languageFromRequest(requestJson)
        if (requestJson.isNullOrBlank()) {
            startVpnForeground(buildNotification(
                notificationText(R.string.vpn_notification_invalid_request, language),
                language,
            ))
            emitState("error", errorMessage = "Missing native connection request")
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }
        if (running || engineHandle >= 0 || blackhole != null) {
            emitState("error", errorMessage = "Disconnect the active tunnel or its Kill Switch before reconnecting")
            return START_NOT_STICKY
        }
        lastRequestJson = requestJson
        cleanStop = false
        startVpnForeground(buildNotification(
            notificationText(R.string.vpn_notification_connecting, language),
            language,
        ))
        emitState("connecting")
        executor.execute { establish(requestJson) }
        // Never restart into a null intent: doing so could discard the only
        // in-memory secrets or leave a kill-switch fd without its owner.
        return START_NOT_STICKY
    }

    private fun establish(requestJson: String) {
        if (cleanStop) {
            cancelEstablishment()
            return
        }
        var request: NativeRequest? = null
        try {
            val parsedRequest = NativeRequest.parse(requestJson)
            request = parsedRequest
            currentRequest = parsedRequest
            if (cleanStop) {
                cancelEstablishment()
                return
            }
            emitState("connecting")
            val config = buildAndValidateConfig(parsedRequest)
            val baseRoutes = config.peers.flatMap { peer ->
                peer.allowedIps.map { network ->
                    IpNetwork(network.address, network.mask)
                }
            }
            val configuredDns = linkedSetOf<InetAddress>()
            configuredDns.addAll(config.`interface`.dnsServers)
            val customDns = parsedRequest.settings.optJSONArray("customDns") ?: JSONArray()
            for (i in 0 until customDns.length()) {
                configuredDns.add(InetAddresses.parse(customDns.getString(i)))
            }
            val ipv4 = parsedRequest.settings.optBoolean("ipv4", true)
            val ipv6 = parsedRequest.settings.optBoolean("ipv6", true)
            require(ipv4 || ipv6) { "At least one IP family must be enabled" }
            // Adding an address, route, or DNS server implicitly enables its
            // family in VpnService. Filter all of them so a disabled family
            // remains blocked instead of being accidentally allowed here.
            val dns = configuredDns.toList().filter { address ->
                (ipv4 && address.address.size == 4) || (ipv6 && address.address.size == 16)
            }
            val tunnelAddresses = config.`interface`.addresses.filter { network ->
                (ipv4 && network.address.address.size == 4) ||
                    (ipv6 && network.address.address.size == 16)
            }
            require(tunnelAddresses.isNotEmpty()) { "No tunnel address for the enabled IP families" }
            val killSwitchRequested = parsedRequest.settings.optBoolean("killSwitch", false)
            val dnsLeakProtection = parsedRequest.settings.optBoolean("dnsLeakProtection", false)
            val plan = RoutePlanner.plan(
                mode = parsedRequest.mode,
                baseRoutes = baseRoutes,
                rules = parsedRequest.rules,
                dnsServers = dns,
                dnsLeakProtection = dnsLeakProtection,
                ipv4 = ipv4,
                ipv6 = ipv6,
                killSwitch = killSwitchRequested,
                singlePeer = config.peers.size == 1,
            )
            currentPlan = plan
            dnsServers = dns
            routes = plan.routes

            // Resolve peer endpoints before producing the userspace config. The
            // official parser performs the same validation as WireGuard for Android.
            for (peer in config.peers) {
                val endpoint = peer.endpoint.orElse(null)
                    ?: throw IllegalArgumentException("WireGuard peer is missing an endpoint")
                val resolvedEndpoint = endpoint.resolved.orElse(null)
                    ?: throw IllegalArgumentException("Cannot resolve WireGuard endpoint ${endpoint.host}")
                val resolvedAddress = IpRules.parseNumeric(resolvedEndpoint.host)
                    ?: throw IllegalArgumentException("WireGuard endpoint resolved to a non-numeric address")
                val endpointIsIpv4 = resolvedAddress.address.size == 4
                require((ipv4 && endpointIsIpv4) || (ipv6 && !endpointIsIpv4)) {
                    "WireGuard endpoint family is disabled"
                }
            }
            val userspaceConfig = filterUserspaceConfigFamilies(
                config.toWgUserspaceString(),
                ipv4 = ipv4,
                ipv6 = ipv6,
            )
            val mtu = parsedRequest.settings.optInt("mtu", config.`interface`.mtu.orElse(1420))
            require(mtu in 576..65535) { "MTU must be between 576 and 65535" }

            val builder = Builder().apply {
                setSession("ESMAIRO-V")
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    setBlocking(true)
                    setMetered(false)
                }
                for (network in tunnelAddresses) {
                    addAddress(network.address, network.mask)
                }
                for (server in dns) addDnsServer(server.hostAddress)
                for (domain in config.`interface`.dnsSearchDomains) addSearchDomain(domain)
                for (route in plan.routes) addRoute(route.address.hostAddress, route.prefixLength)
                for (pkg in plan.allowedApps) addAllowedApplication(pkg)
                for (pkg in plan.disallowedApps) addDisallowedApplication(pkg)
                setMtu(mtu)
                // There is no disallowFamily API. A family is blocked by
                // default when it has no address, route, or DNS server; the
                // lists above are filtered accordingly. In split/bypass modes
                // explicitly allow only enabled families to use the underlying
                // network. A single-peer full-tunnel Kill Switch keeps the
                // default-route behavior instead of opening a fall-through.
                // Match the official backend: a single-peer default route is
                // already a lockdown, even when the optional Kill Switch UI
                // setting is off. allowFamily() must not re-open a fall-through
                // for that configuration. Split/direct-exception plans do not
                // have a default route and deliberately permit fall-through.
                val fullLockdown = config.peers.size == 1 &&
                    plan.routes.any { route ->
                        route.prefixLength == 0 &&
                            ((ipv4 && route.isIpv4) || (ipv6 && !route.isIpv4))
                    }
                if (!fullLockdown) {
                    if (ipv4) allowFamily(OsConstants.AF_INET)
                    if (ipv6) allowFamily(OsConstants.AF_INET6)
                }
                setUnderlyingNetworks(null)
            }

            if (cleanStop) {
                cancelEstablishment()
                return
            }
            // Fail before creating a TUN fd if the official native library cannot
            // be loaded; this avoids a connected-looking but non-working tunnel.
            if (WireGuardNative.version().isNullOrBlank()) {
                throw IllegalStateException("Official WireGuard engine is unavailable")
            }
            val tun = builder.establish()
                ?: throw IllegalStateException("VpnService.establish() returned null; VPN permission is required")
            if (cleanStop) {
                runCatching { tun.close() }
                cancelEstablishment()
                return
            }
            // Duplicate while tun still owns the original descriptor, then
            // transfer only the original integer fd to the native engine.
            val retainedBlackhole = try {
                tun.dup() ?: throw IllegalStateException("Could not duplicate the VPN descriptor")
            } catch (t: Throwable) {
                runCatching { tun.close() }
                throw t
            }
            if (cleanStop) {
                runCatching { retainedBlackhole.close() }
                runCatching { tun.close() }
                cancelEstablishment()
                return
            }
            val engineFd = try {
                tun.detachFd()
            } catch (t: Throwable) {
                runCatching { retainedBlackhole.close() }
                runCatching { tun.close() }
                throw t
            }
            runCatching { tun.close() }
            blackhole = retainedBlackhole
            if (cleanStop) {
                // The native engine has not received this fd yet. adoptFd()
                // transfers ownership of the original descriptor; fromFd()
                // would only duplicate it and leave the original open.
                runCatching { ParcelFileDescriptor.adoptFd(engineFd).close() }
                cancelEstablishment()
                return
            }
            // The JNI boundary owns engineFd from this point onward. WireGuard's
            // Go entry point closes it on native error paths; the wrapper closes
            // it only when it cannot enter that entry point. Do not close it a
            // second time when turnOn returns a negative handle.
            val handle = WireGuardNative.turnOn("esmairo-vpn", engineFd, userspaceConfig)
            if (handle < 0) {
                runCatching { retainedBlackhole.close() }
                blackhole = null
                throw IllegalStateException("Official WireGuard engine failed to start (code $handle)")
            }
            engineHandle = handle
            if (cleanStop) {
                cancelEstablishment()
                return
            }
            var protectedSockets = 0
            val fd4 = WireGuardNative.getSocketV4(handle)
            val fd6 = WireGuardNative.getSocketV6(handle)
            if (fd4 >= 0) {
                if (!protect(fd4)) throw IllegalStateException("Could not protect WireGuard IPv4 socket")
                protectedSockets++
            }
            if (fd6 >= 0) {
                if (!protect(fd6)) throw IllegalStateException("Could not protect WireGuard IPv6 socket")
                protectedSockets++
            }
            if (protectedSockets == 0) {
                throw IllegalStateException("WireGuard engine did not expose its upstream sockets")
            }
            if (cleanStop) {
                cancelEstablishment()
                return
            }
            // wireguard-go has started, but the UI must not say Connected until
            // the peer's cryptographic handshake is confirmed by IpcGet.
            connectedAt = null
            connectingStartedMs = System.currentTimeMillis()
            running = true
            startWatchdog(handle)
            // onStartCommand already emitted Connecting. Do not emit it again
            // here: a concurrent disconnect must not be overwritten by a stale
            // connecting event after the engine has been torn down.
            if (!cleanStop) emitStats(readStats(handle))
        } catch (t: Throwable) {
            val message = t.message ?: t.javaClass.simpleName
            running = false
            if (cleanStop) {
                cancelEstablishment()
                return
            }
            val killSwitch = request?.settings?.optBoolean("killSwitch", false) == true
            if (killSwitch && blackhole != null) {
                // The TUN interface already exists. Keep a duplicate fd alive
                // and drain it instead of closing the interface and leaking.
                stopEngineOnly()
                startBlackholeDrain()
                emitState("error", errorMessage = "$message; Kill Switch remains active")
            } else {
                stopEngineAndBlackhole(restoreNetwork = true)
                emitState("error", errorMessage = message)
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
            }
        }
    }

    /** Cancels an in-flight establish() without leaving a TUN/native fd behind. */
    private fun cancelEstablishment() {
        // Use the full shutdown path, not just descriptor cleanup. In
        // particular, running must become false before a stale establish()
        // thread can emit a terminal state or accept another start request.
        shutdown(emitDisconnected = false)
        emitState("disconnected")
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    /** Keep the userspace AllowedIPs set consistent with the OS route plan. */
    private fun filterUserspaceConfigFamilies(
        configuration: String,
        ipv4: Boolean,
        ipv6: Boolean,
    ): String = configuration.split('\n').mapNotNull { line ->
        if (!line.startsWith("allowed_ip=")) return@mapNotNull line
        val network = IpRules.parseNetwork(line.substringAfter('='))
            ?: throw IllegalArgumentException("Invalid AllowedIPs entry in native configuration")
        val enabled = (ipv4 && network.isIpv4) || (ipv6 && !network.isIpv4)
        if (enabled) line else null
    }.joinToString("\n")

    private fun buildAndValidateConfig(request: NativeRequest): Config {
        val wg = request.wireGuard ?: throw IllegalArgumentException("Missing WireGuard configuration")
        fun value(key: String, secretKey: String = key): String {
            val fromSecrets = request.secrets.optString(secretKey, "")
            val result = if (fromSecrets.isNotEmpty()) fromSecrets else wg.optString(key, "")
            require(!result.contains('\n') && !result.contains('\r')) { "Invalid newline in $key" }
            return result.trim()
        }
        val privateKey = value("privateKey")
        val publicKey = value("publicKey")
        val endpoint = value("endpoint")
        val allowedIps = value("allowedIPs")
        val address = value("address")
        val dns = value("dns")
        val psk = value("presharedKey")
        require(privateKey.isNotEmpty()) { "WireGuard private key is required" }
        require(publicKey.isNotEmpty()) { "WireGuard peer public key is required" }
        require(endpoint.isNotEmpty()) { "WireGuard endpoint is required" }
        require(allowedIps.isNotEmpty()) { "WireGuard AllowedIPs is required" }
        require(address.isNotEmpty()) { "WireGuard tunnel address is required" }
        val listenPort = wg.optInt("listenPort", 0)
        val mtu = wg.optInt("mtu", 1420)
        val keepalive = wg.optInt("persistentKeepalive", 25)
        val quick = buildString {
            append("[Interface]\n")
            append("PrivateKey = ").append(privateKey).append('\n')
            append("Address = ").append(address).append('\n')
            if (dns.isNotEmpty()) append("DNS = ").append(dns).append('\n')
            if (listenPort > 0) append("ListenPort = ").append(listenPort).append('\n')
            if (mtu > 0) append("MTU = ").append(mtu).append('\n')
            append("\n[Peer]\n")
            append("PublicKey = ").append(publicKey).append('\n')
            if (psk.isNotEmpty()) append("PresharedKey = ").append(psk).append('\n')
            append("Endpoint = ").append(endpoint).append('\n')
            append("AllowedIPs = ").append(allowedIps).append('\n')
            if (keepalive > 0) {
                append("PersistentKeepalive = ").append(keepalive).append('\n')
            }
        }
        return Config.parse(quick.byteInputStream(Charsets.UTF_8))
    }

    private fun startWatchdog(handle: Int) {
        watchdogTask?.cancel(false)
        watchdogTask = watchdog.scheduleWithFixedDelay({
            if (!running || engineHandle != handle) return@scheduleWithFixedDelay
            try {
                val config = WireGuardNative.getConfig(handle)
                if (config == null) {
                    onEngineLost(handle)
                } else {
                    emitStats(parseStats(config))
                    if (connectedAt == null) {
                        if (hasConfirmedHandshake(config)) {
                            connectedAt = Instant.now().toString()
                            emitState("connected")
                        } else if (System.currentTimeMillis() - connectingStartedMs > 60_000) {
                            onEngineLost(handle, "WireGuard handshake was not confirmed")
                        }
                    }
                }
            } catch (t: Throwable) {
                onEngineLost(handle)
            }
        }, 1, 1, TimeUnit.SECONDS)
    }

    private fun hasConfirmedHandshake(config: String): Boolean {
        for (line in config.lineSequence()) {
            if (line.startsWith("last_handshake_time_sec=")) {
                val seconds = line.substringAfter('=').toLongOrNull() ?: 0L
                if (seconds > 0) return true
            }
        }
        return false
    }

    private fun onEngineLost(handle: Int, reason: String = "WireGuard tunnel stopped unexpectedly") {
        synchronized(lifecycleLock) {
            if (!running || engineHandle != handle || cleanStop) return
            running = false
            engineHandle = -1
            watchdogTask?.cancel(false)
            runCatching { WireGuardNative.turnOff(handle) }
            val killSwitch = currentRequest?.settings?.optBoolean("killSwitch", false) == true
            if (killSwitch) {
                startBlackholeDrain()
                emitState(
                    "error",
                    errorMessage = "$reason; Kill Switch is blackholing routed traffic",
                )
                // Keep the foreground service and its blackhole fd alive. This
                // is deliberately not reported as a healthy connection.
                val language = currentRequest?.language ?: "en"
                mainHandler.post {
                    buildNotification(
                        notificationText(R.string.vpn_notification_kill_switch_active, language),
                        language,
                    ).let { notification ->
                        val manager = getSystemService(NotificationManager::class.java)
                        manager?.notify(NOTIF_ID, notification)
                    }
                }
            } else {
                stopEngineAndBlackhole(restoreNetwork = true)
                emitState("error", errorMessage = reason)
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
            }
        }
    }

    private fun startBlackholeDrain() {
        if (drainThread != null) return
        val fd = blackhole ?: return
        drainThread = Thread({
            val buffer = ByteArray(32767)
            try {
                val input = FileInputStream(fd.fileDescriptor)
                while (!cleanStop && !Thread.currentThread().isInterrupted) {
                    val count = input.read(buffer)
                    if (count < 0) break
                    // Deliberately discard: this is a fail-closed blackhole.
                }
            } catch (_: Exception) {
                // Closing the descriptor is the normal way to stop the drain.
            }
        }, "esmairo-kill-switch-blackhole")
        drainThread?.isDaemon = true
        drainThread?.start()
    }

    private fun stopEngineOnly() {
        watchdogTask?.cancel(false)
        watchdogTask = null
        val handle = engineHandle
        engineHandle = -1
        if (handle >= 0) runCatching { WireGuardNative.turnOff(handle) }
    }

    private fun stopEngineAndBlackhole(restoreNetwork: Boolean) {
        stopEngineOnly()
        if (!restoreNetwork) return
        val fd = blackhole
        blackhole = null
        runCatching { fd?.close() }
        drainThread?.interrupt()
        drainThread = null
    }

    private fun shutdown(emitDisconnected: Boolean = true) {
        cleanStop = true
        running = false
        stopEngineAndBlackhole(restoreNetwork = true)
        connectedAt = null
        currentRequest = null
        currentPlan = null
        dnsServers = emptyList()
        routes = emptyList()
        if (emitDisconnected) emitState("disconnected")
    }

    override fun onRevoke() {
        shutdown()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
        super.onRevoke()
    }

    /** Marks an explicit user disconnect so onDestroy does not retain a blackhole. */
    fun requestDisconnect() {
        cleanStop = true
    }

    fun handleNetworkChange(context: Context) {
        val request = currentRequest ?: return
        val reconnect = request.settings.optBoolean("autoReconnect", false)
        if (request.settings.optBoolean("killSwitch", false)) {
            // A network change invalidates the upstream route. Stop forwarding
            // but retain the blackhole; automatic reconnection is deliberately
            // not attempted until the user explicitly reconnects.
            running = false
            stopEngineOnly()
            startBlackholeDrain()
            emitState("error", errorMessage = "Network changed; Kill Switch remains active")
            return
        }
        val requestJson = lastRequestJson
        cleanStop = true
        shutdown()
        stopForeground(STOP_FOREGROUND_REMOVE)
        if (reconnect && requestJson != null) {
            cleanStop = false
            reconnect(context)
        } else {
            stopSelf()
        }
    }

    override fun onDestroy() {
        val retainBlackhole = !cleanStop && blackhole != null &&
            currentRequest?.settings?.optBoolean("killSwitch", false) == true
        if (retainBlackhole) {
            running = false
            stopEngineOnly()
            startBlackholeDrain()
            // The service object may be destroyed by Android. Transfer the
            // fail-closed descriptor to the companion so Disconnect can still
            // remove it instead of leaving an unrecoverable blackhole.
            retainedBlackhole = blackhole
            retainedDrainThread = drainThread
            blackhole = null
            drainThread = null
            emitState("error", errorMessage = "VPN service stopped; Kill Switch blackhole remains active")
        } else {
            // Keep a terminal native error visible after stopSelf(); an
            // explicit user disconnect has cleanStop=true and still emits the
            // normal disconnected transition.
            shutdown(emitDisconnected = cleanStop || lastError == null)
            stopForeground(STOP_FOREGROUND_REMOVE)
        }
        executor.shutdownNow()
        watchdog.shutdownNow()
        if (instance === this) instance = null
        super.onDestroy()
    }

    fun hasActiveTunnel(): Boolean = running || engineHandle >= 0 || blackhole != null

    fun dnsStatus(): Map<String, Any> = mapOf(
        "status" to if (running && connectedAt != null) "ok" else "idle",
        "servers" to dnsServers.joinToString(",") { it.hostAddress },
        "routes" to routes.joinToString(",") { it.toString() },
    )

    fun stateSnapshot(): Map<String, Any?> {
        val status = when {
            running && connectedAt != null -> "connected"
            running -> "connecting"
            lastError != null -> "error"
            else -> "disconnected"
        }
        return mapOf(
            "status" to status,
            "serverName" to currentRequest?.serverName,
            "errorMessage" to lastError,
            "activeProtocol" to "wireguard",
            "connectedAt" to if (status == "connected") connectedAt else null,
            "tunnelMode" to currentRequest?.mode,
        )
    }

    private fun emitState(
        status: String,
        serverName: String? = currentRequest?.serverName,
        errorMessage: String? = null,
    ) {
        lastError = if (status == "error") errorMessage else null
        val map = mutableMapOf<String, Any?>(
            "status" to status,
            "serverName" to serverName,
            "errorMessage" to errorMessage,
            "activeProtocol" to "wireguard",
            "connectedAt" to if (status == "connected") connectedAt else null,
            "tunnelMode" to currentRequest?.mode,
        )
        lastStateSnapshot = map
        mainHandler.post { StateStreamHandler.emit(map) }
    }

    private data class Stats(val rx: Long, val tx: Long)

    private fun readStats(handle: Int): Stats {
        val config = WireGuardNative.getConfig(handle) ?: return Stats(0, 0)
        return parseStats(config)
    }

    private fun parseStats(config: String): Stats {
        var rx = 0L
        var tx = 0L
        for (line in config.lineSequence()) {
            when {
                line.startsWith("rx_bytes=") -> rx += line.substringAfter('=').toLongOrNull() ?: 0L
                line.startsWith("tx_bytes=") -> tx += line.substringAfter('=').toLongOrNull() ?: 0L
            }
        }
        return Stats(rx, tx)
    }

    private fun emitStats(stats: Stats) {
        val map = mapOf(
            "rxTotalBytes" to stats.rx,
            "txTotalBytes" to stats.tx,
            // The official engine exposes cumulative counters, not a rate. Keep
            // speed at zero rather than inventing a measurement.
            "rxSpeedBps" to 0.0,
            "txSpeedBps" to 0.0,
        )
        mainHandler.post { StatsStreamHandler.emit(map) }
    }

    private fun startVpnForeground(notification: Notification) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                NOTIF_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE,
            )
        } else {
            startForeground(NOTIF_ID, notification)
        }
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(CHANNEL_ID, "VPN", NotificationManager.IMPORTANCE_LOW)
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
    }

    private fun languageFromRequest(requestJson: String?): String {
        if (requestJson.isNullOrBlank()) return "en"
        val language = runCatching {
            JSONObject(requestJson).optString("language", "en")
        }.getOrDefault("en")
        return if (language in setOf("en", "fa", "ar")) language else "en"
    }

    private fun localizedContext(language: String): Context {
        val locale = Locale.forLanguageTag(
            if (language in setOf("en", "fa", "ar")) language else "en",
        )
        val configuration = Configuration(resources.configuration)
        configuration.setLocale(locale)
        configuration.setLayoutDirection(locale)
        return createConfigurationContext(configuration)
    }

    private fun notificationText(resource: Int, language: String): String =
        localizedContext(language).getString(resource)

    private fun buildNotification(text: String, language: String = "en"): Notification {
        val context = localizedContext(language)
        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
            ?: Intent(context, MainActivity::class.java)
        val pending = PendingIntent.getActivity(
            context,
            0,
            launch,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        return NotificationCompat.Builder(context, CHANNEL_ID)
            .setContentTitle(context.getString(R.string.app_name))
            .setContentText(text)
            .setSmallIcon(android.R.drawable.ic_lock_idle_lock)
            .setContentIntent(pending)
            .setOngoing(true)
            .build()
    }

    companion object {
        const val EXTRA_REQUEST_JSON = "esmairo_request_json"
        private const val CHANNEL_ID = "esmairo_vpn"
        private const val NOTIF_ID = 1

        @Volatile var instance: EsmairoVpnService? = null
            private set
        @Volatile var lastRequestJson: String? = null
            private set
        @Volatile private var retainedBlackhole: ParcelFileDescriptor? = null
        @Volatile private var retainedDrainThread: Thread? = null
        @Volatile private var lastStateSnapshot: Map<String, Any?>? = null

        fun lastKnownStateSnapshot(): Map<String, Any?> = lastStateSnapshot
            ?: mapOf("status" to "disconnected", "activeProtocol" to "wireguard")

        /** Snapshot used when Android has destroyed the service object. */
        fun retainedStateSnapshot(): Map<String, Any?>? {
            if (retainedBlackhole == null) return null
            return mapOf(
                "status" to "error",
                "errorMessage" to "VPN service stopped; Kill Switch blackhole remains active",
                "activeProtocol" to "wireguard",
            )
        }

        /** Removes a blackhole retained after an unexpected service destruction. */
        fun disconnectRetained(context: Context): Boolean {
            val fd = retainedBlackhole ?: return false
            retainedBlackhole = null
            runCatching { fd.close() }
            retainedDrainThread?.interrupt()
            retainedDrainThread = null
            context.stopService(Intent(context, EsmairoVpnService::class.java))
            return true
        }

        fun reconnect(context: Context): Boolean {
            if (retainedBlackhole != null) disconnectRetained(context)
            val json = lastRequestJson ?: return false
            val intent = Intent(context, EsmairoVpnService::class.java)
                .putExtra(EXTRA_REQUEST_JSON, json)
            context.startForegroundService(intent)
            return true
        }

        fun onNetworkChange(context: Context) {
            instance?.handleNetworkChange(context)
        }
    }
}
