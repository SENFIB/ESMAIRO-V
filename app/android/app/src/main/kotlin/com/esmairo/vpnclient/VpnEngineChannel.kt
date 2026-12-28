package com.esmairo.vpnclient

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class VpnEngineChannel(private val activity: Activity) : MethodChannel.MethodCallHandler {
    private val ikev2 = PlatformIkev2Engine(activity)
    private val wireguard = WireGuardEngine(activity)
    private val openvpn = OpenVpnExternalEngine(activity)
    private var activeProtocol: String? =
        if (ikev2.ownsProvisionedProfile()) "ikev2" else null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "getCapabilities" && !validVersion(call, result)) return
        when (call.method) {
            "getCapabilities" -> result.success(capabilities())
            "connect" -> handleConnect(call, result)
            "disconnect" -> {
                when (activeProtocol) {
                    "wireguard" -> wireguard.disconnect()
                    "ikev2" -> ikev2.disconnect()
                    "openvpn" -> openvpn.disconnect()
                    else -> StateStreamHandler.emit(mapOf("status" to "disconnected"))
                }
                activeProtocol = null
                result.success(null)
            }
            "listApps" -> result.success(listInstalledApps(activity))
            "getRouteTable" -> result.success(routeTable(activity))
            "getDnsStatus" -> result.success(dnsStatus(activity))
            else -> result.notImplemented()
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int) {
        when (requestCode) {
            PlatformIkev2Engine.REQUEST_CODE -> ikev2.onPermissionResult(resultCode)
            WireGuardEngine.REQUEST_CODE -> wireguard.onPermissionResult(resultCode)
            OpenVpnExternalEngine.API_PERMISSION_REQUEST_CODE,
            OpenVpnExternalEngine.VPN_PERMISSION_REQUEST_CODE ->
                openvpn.onPermissionResult(requestCode, resultCode)
        }
    }

    fun close() {
        wireguard.close()
        openvpn.close()
        ikev2.disconnect()
    }

    private fun validVersion(call: MethodCall, result: MethodChannel.Result): Boolean {
        val version = call.argument<Number>("interfaceVersion")?.toInt()
        if (version != INTERFACE_VERSION) {
            result.error(
                "INTERFACE_VERSION_MISMATCH",
                "Native interface v$INTERFACE_VERSION cannot accept Dart interface v$version.",
                mapOf("component" to "android_method_channel", "retryable" to false),
            )
            return false
        }
        return true
    }

    private fun handleConnect(call: MethodCall, result: MethodChannel.Result) {
        val profile = call.argument<Map<*, *>>("profile")
        val credentials = call.argument<Map<*, *>>("credentials") ?: emptyMap<String, String>()
        val settings = call.argument<Map<*, *>>("settings") ?: emptyMap<String, Any>()
        val rules = call.argument<List<*>>("rules") ?: emptyList<Any>()
        val mode = call.argument<String>("mode") ?: "full"
        if (profile == null) {
            result.error(
                "INVALID_PROFILE",
                "Profile payload is missing.",
                mapOf("component" to "android_method_channel", "retryable" to false),
            )
            return
        }
        val protocol = profile["vpnType"] as? String
        val platformLockdown = isSystemLockdownEnabled()
        val nativeSettings = settings + ("platformLockdown" to platformLockdown)
        val policyFailure = AndroidVpnPolicy.validateConnect(
            Build.VERSION.SDK_INT,
            protocol,
            mode,
            nativeSettings,
            rules,
            platformLockdown,
            openvpn.isAvailable(),
        )
        if (policyFailure != null) {
            result.error(
                policyFailure.code,
                policyFailure.message,
                mapOf("component" to policyFailure.component, "retryable" to false),
            )
            return
        }
        if (protocol == "openvpn" && !openvpn.canConnect()) {
            result.error(
                "INVALID_STATE_TRANSITION",
                "An OpenVPN attempt is already active; disconnect or wait for its terminal state before retrying.",
                mapOf("component" to "android_openvpn_state", "retryable" to false),
            )
            return
        }
        activeProtocol = protocol
        when (protocol) {
            "ikev2" -> ikev2.connect(profile, credentials, mode, nativeSettings)
            "wireguard" -> wireguard.connect(profile, credentials, rules, mode, nativeSettings)
            "openvpn" -> openvpn.connect(profile, credentials, mode, nativeSettings)
        }
        result.success(null)
    }

    private fun diagnosticsState(protocol: String): String {
        if (activeProtocol != protocol) return "idle"
        return StateStreamHandler.status() ?: "initializing"
    }

    private fun diagnosticsError(protocol: String): String {
        if (activeProtocol != protocol) return ""
        return StateStreamHandler.errorMessage().orEmpty()
    }

    private fun capabilities(): Map<String, Any> {
        val platformLockdown = isSystemLockdownEnabled()
        val openVpnAvailable = openvpn.isAvailable()
        return mapOf(
            "interfaceVersion" to INTERFACE_VERSION,
            "platform" to "android",
            "osVersion" to "API ${Build.VERSION.SDK_INT}",
            "protocols" to AndroidVpnPolicy.protocols(
                Build.VERSION.SDK_INT,
                openVpnAvailable,
            ),
            "appRouting" to false,
            "domainRouting" to false,
            "ipRouting" to false,
            "killSwitch" to platformLockdown,
            "dnsProtection" to platformLockdown,
            "protocolCapabilities" to mapOf(
                "ikev2" to mapOf(
                    "appRouting" to false,
                    "domainRouting" to false,
                    "ipRouting" to false,
                    "killSwitch" to platformLockdown,
                    "dnsProtection" to platformLockdown,
                ),
                "wireguard" to mapOf(
                    "appRouting" to true,
                    "domainRouting" to false,
                    "ipRouting" to true,
                    "killSwitch" to platformLockdown,
                    "dnsProtection" to platformLockdown,
                ),
                "openvpn" to mapOf(
                    "appRouting" to false,
                    "domainRouting" to false,
                    "ipRouting" to false,
                    "killSwitch" to false,
                    "dnsProtection" to false,
                ),
            ),
            "engineDiagnostics" to mapOf(
                "ikev2" to mapOf(
                    "backend" to "Android VpnManager/Ikev2VpnProfile",
                    "availability" to if (ikev2.supported()) "available" else "unavailable",
                    "initialization" to "lazy",
                    "state" to diagnosticsState("ikev2"),
                    "error" to diagnosticsError("ikev2"),
                ),
                "wireguard" to mapOf(
                    "backend" to "WireGuard GoBackend",
                    "availability" to if (Build.VERSION.SDK_INT >= 26) "available" else "unavailable",
                    "initialization" to "lazy",
                    "state" to diagnosticsState("wireguard"),
                    "error" to diagnosticsError("wireguard"),
                ),
                "openvpn" to mapOf(
                    "backend" to "OpenVPN for Android external AIDL API",
                    "availability" to if (openVpnAvailable) "available" else "dependencyMissing",
                    "initialization" to if (openVpnAvailable) "lazy" else "notInitialized",
                    "state" to diagnosticsState("openvpn"),
                    "error" to if (openVpnAvailable) diagnosticsError("openvpn") else
                        "Install de.blinkt.openvpn and grant external API permission.",
                ),
            ),
        )
    }

    private fun isSystemLockdownEnabled(): Boolean = runCatching {
        val alwaysOnPackage = Settings.Secure.getString(
            activity.contentResolver,
            "always_on_vpn_app",
        )
        val lockdown = Settings.Secure.getInt(
            activity.contentResolver,
            "lockdown_vpn",
            0,
        ) == 1
        alwaysOnPackage == activity.packageName && lockdown
    }.getOrDefault(false)

    private fun listInstalledApps(context: Context): List<Map<String, String>> {
        val packageManager = context.packageManager
        val launcher = Intent(Intent.ACTION_MAIN).apply {
            addCategory(Intent.CATEGORY_LAUNCHER)
        }
        return packageManager.queryIntentActivities(launcher, 0)
            .map { it.activityInfo.applicationInfo }
            .distinctBy { it.packageName }
            .sortedBy { packageManager.getApplicationLabel(it).toString().lowercase() }
            .map {
                mapOf(
                    "name" to packageManager.getApplicationLabel(it).toString(),
                    "package" to it.packageName,
                    "path" to it.sourceDir,
                )
            }
    }

    private fun routeTable(context: Context): String {
        val connectivity = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val network = connectivity.activeNetwork ?: return "(no active network)"
        val properties = connectivity.getLinkProperties(network) ?: return "(no link properties)"
        return properties.routes.joinToString(separator = "\n") { it.toString() }
    }

    private fun dnsStatus(context: Context): Map<String, Any> {
        val connectivity = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val properties = connectivity.activeNetwork?.let(connectivity::getLinkProperties)
        return mapOf(
            "status" to if (properties == null) "unavailable" else "ok",
            "servers" to (properties?.dnsServers?.map { it.hostAddress ?: it.toString() } ?: emptyList<String>()),
            "privateDnsActive" to if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                properties?.isPrivateDnsActive ?: false
            } else false,
            "privateDnsServerName" to if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                properties?.privateDnsServerName ?: ""
            } else "",
        )
    }

    companion object {
        private const val INTERFACE_VERSION = 1
    }
}

object StateStreamHandler : EventChannel.StreamHandler {
    private var sink: EventChannel.EventSink? = null
    private var latest: Map<String, Any?> = mapOf("status" to "disconnected")

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        // Replay only the last native state. Never synthesize a connected or
        // connecting state while Flutter is attaching a new listener.
        events?.success(latest)
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    fun emit(event: Map<String, Any?>) {
        latest = event
        sink?.success(event)
    }

    fun status(): String? = latest["status"] as? String

    fun errorMessage(): String? = latest["errorMessage"] as? String
}

object StatsStreamHandler : EventChannel.StreamHandler {
    private var sink: EventChannel.EventSink? = null

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    fun emit(rx: Long, tx: Long, rxSpeed: Double, txSpeed: Double) {
        sink?.success(
            mapOf(
                "rxTotalBytes" to rx,
                "txTotalBytes" to tx,
                "rxSpeedBps" to rxSpeed,
                "txSpeedBps" to txSpeed,
            ),
        )
    }
}
