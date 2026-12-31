package com.esmairo.vpnclient

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.VpnService
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File

/** Flutter <-> native bridge. Unsupported operations return errors, never fake success. */
class VpnEngineChannel(private val activity: Activity) : MethodChannel.MethodCallHandler {
    companion object {
        const val VPN_REQUEST_CODE = 1001
        const val EXTRA_ENGINE = "engine"
        const val EXTRA_PROTOCOL = "activeProtocol"
        var pendingConnectIntent: Intent? = null
        var pendingConnectCancelled: Boolean = false
        var pendingProtocol: String = "wireguard"
        var lastRequestJson: String? = null
        var lastProtocol: String = "wireguard"

        fun rememberRequest(intent: Intent) {
            val json = intent.getStringExtra(EsmairoVpnService.EXTRA_REQUEST_JSON)
            if (!json.isNullOrBlank()) {
                lastRequestJson = json
                lastProtocol = intent.getStringExtra(EXTRA_ENGINE) ?: protocolFromRequest(json)
            }
        }

        fun protocolFromRequest(json: String): String = try {
            JSONObject(json).optJSONObject("profile")?.optString("vpnType", "wireguard")
                ?: "wireguard"
        } catch (_: Exception) {
            "wireguard"
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "connect" -> handleConnect(call, result)
            "disconnect" -> {
                if (pendingConnectIntent != null) {
                    pendingConnectIntent = null
                    pendingConnectCancelled = true
                    StateStreamHandler.emit(mapOf("status" to "disconnected", "activeProtocol" to pendingProtocol))
                    result.success(null)
                } else {
                    var handled = false
                    if (Ikev2Engine.isActive()) {
                        Ikev2Engine.disconnect()
                        handled = true
                    }
                    val service = EsmairoVpnService.instance
                    if (service != null) {
                        service.requestDisconnect()
                        activity.stopService(Intent(activity, EsmairoVpnService::class.java))
                        handled = true
                    } else if (EsmairoVpnService.disconnectRetained(activity)) {
                        StateStreamHandler.emit(mapOf("status" to "disconnected"))
                        handled = true
                    }
                    // Disconnect is idempotent when there is no native tunnel.
                    if (!handled) StateStreamHandler.emit(mapOf("status" to "disconnected"))
                    result.success(null)
                }
            }
            "reconnectLast" -> {
                val json = lastRequestJson
                    ?: EsmairoVpnService.lastRequestJson
                    ?: Ikev2Engine.lastRequestJson
                if (json.isNullOrBlank()) {
                    result.error("NO_SAVED_REQUEST", "No in-memory connection request is available", null)
                } else {
                    handleConnect(MethodCall("connect", mapOf("requestJson" to json)), result)
                }
            }
            "listApps" -> try {
                result.success(listInstalledApps(activity))
            } catch (e: Exception) {
                result.error("APPS_UNAVAILABLE", e.message, null)
            }
            "getRouteTable" -> try {
                result.success(readRouteTable())
            } catch (e: Exception) {
                result.error("ROUTES_UNAVAILABLE", e.message, null)
            }
            "getDnsStatus" -> {
                val wg = EsmairoVpnService.instance
                if (Ikev2Engine.isActive() || (wg == null && lastProtocol == "ikev2")) {
                    result.success(Ikev2Engine.dnsStatus())
                } else {
                    result.success(
                        wg?.dnsStatus()
                            ?: mapOf("status" to "unavailable", "note" to "VPN service is not running")
                    )
                }
            }
            "simulateNetworkChange" -> {
                if (Ikev2Engine.isActive()) {
                    Ikev2Engine.onNetworkChange()
                    result.success(null)
                } else if (EsmairoVpnService.instance == null) {
                    result.error("NOT_CONNECTED", "VPN service is not running", null)
                } else {
                    EsmairoVpnService.onNetworkChange(activity)
                    result.success(null)
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun handleConnect(call: MethodCall, result: MethodChannel.Result) {
        val requestJson = call.argument<String>("requestJson")
        if (requestJson.isNullOrBlank()) {
            result.error("BAD_ARGS", "requestJson missing", null)
            return
        }
        val protocol = protocolFromRequest(requestJson)
        if (protocol == "ikev2") {
            try {
                Ikev2Engine.validate(requestJson)
                if (!Ikev2Engine.isNativeAvailable) {
                    result.error("IKEV2_UNAVAILABLE", "strongSwan native IKEv2 engine is unavailable for this device/ABI", null)
                    return
                }
            } catch (e: Exception) {
                result.error("BAD_IKEV2_REQUEST", e.message ?: "Invalid IKEv2 request", null)
                return
            }
        } else if (protocol != "wireguard") {
            result.error("UNSUPPORTED_PROTOCOL", "The $protocol native engine is not registered", null)
            return
        }
        if (EsmairoVpnService.instance?.hasActiveTunnel() == true || Ikev2Engine.isActive()) {
            result.error("VPN_ACTIVE", "Disconnect the active tunnel before reconnecting", null)
            return
        }
        if (EsmairoVpnService.retainedStateSnapshot() != null) {
            result.error("KILL_SWITCH_ACTIVE", "Disconnect the retained Kill Switch before reconnecting", null)
            return
        }
        if (pendingConnectIntent != null) {
            result.error("CONSENT_PENDING", "Android VPN permission is already awaiting a response", null)
            return
        }
        pendingConnectCancelled = false
        pendingProtocol = protocol
        lastRequestJson = requestJson
        lastProtocol = protocol
        val intent = Intent(activity, EsmairoVpnService::class.java)
            .putExtra(EsmairoVpnService.EXTRA_REQUEST_JSON, requestJson)
            .putExtra(EXTRA_ENGINE, protocol)
        try {
            val prepared = VpnService.prepare(activity)
            if (prepared != null) {
                pendingConnectIntent = intent
                activity.startActivityForResult(prepared, VPN_REQUEST_CODE)
                result.success("awaiting-consent")
            } else {
                pendingConnectIntent = null
                MainActivity.startVpn(activity, intent)
                result.success(if (protocol == "ikev2") "connecting" else "connecting")
            }
        } catch (e: Exception) {
            pendingConnectIntent = null
            result.error("VPN_START_FAILED", e.message ?: e.javaClass.simpleName, null)
        }
    }

    private fun listInstalledApps(context: Context): List<Map<String, String>> {
        val pm = context.packageManager
        val applications = if (android.os.Build.VERSION.SDK_INT >= 33) {
            pm.getInstalledApplications(PackageManager.ApplicationInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            pm.getInstalledApplications(0)
        }
        return applications.map { info ->
            val label = try { pm.getApplicationLabel(info).toString() } catch (_: Exception) { info.packageName }
            mapOf(
                "name" to label,
                "package" to info.packageName,
                "path" to info.sourceDir,
            )
        }.sortedBy { it.getValue("name").lowercase() }
    }

    private fun readRouteTable(): String {
        val ipv4 = runCatching { File("/proc/net/route").readText() }
            .getOrElse { "(IPv4 route table unavailable: ${it.message})" }
        val ipv6 = runCatching { File("/proc/net/ipv6_route").readText() }
            .getOrElse { "(IPv6 route table unavailable: ${it.message})" }
        return "IPv4:\n$ipv4\nIPv6:\n$ipv6"
    }
}

/** Forwards connection state to Dart via EventChannel. */
object StateStreamHandler : io.flutter.plugin.common.EventChannel.StreamHandler {
    private var sink: io.flutter.plugin.common.EventChannel.EventSink? = null
    override fun onListen(args: Any?, events: io.flutter.plugin.common.EventChannel.EventSink?) {
        sink = events
        val wg = EsmairoVpnService.instance
        val wgActive = wg?.hasActiveTunnel() == true || EsmairoVpnService.retainedStateSnapshot() != null
        val snapshot = when {
            wgActive -> wg?.stateSnapshot()
                ?: EsmairoVpnService.retainedStateSnapshot()
                ?: EsmairoVpnService.lastKnownStateSnapshot()
            Ikev2Engine.stateSnapshot() != null -> Ikev2Engine.stateSnapshot()
            else -> wg?.stateSnapshot()
                ?: EsmairoVpnService.retainedStateSnapshot()
                ?: EsmairoVpnService.lastKnownStateSnapshot()
        }
        events?.success(snapshot)
    }
    override fun onCancel(args: Any?) { sink = null }
    fun emit(map: Map<String, Any?>) { sink?.success(map) }
}

/** Forwards transfer statistics to Dart via EventChannel. */
object StatsStreamHandler : io.flutter.plugin.common.EventChannel.StreamHandler {
    private var sink: io.flutter.plugin.common.EventChannel.EventSink? = null
    override fun onListen(args: Any?, events: io.flutter.plugin.common.EventChannel.EventSink?) {
        sink = events
    }
    override fun onCancel(args: Any?) { sink = null }
    fun emit(map: Map<String, Any?>) { sink?.success(map) }
}
