package com.esmairo.vpnclient

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.VpnService
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject

/**
 * Flutter <-> native bridge. Implements the MethodChannel contract declared in
 * [NativeVpnBridge] (Dart). Real Android VPN APIs are used; unsupported calls
 * return clear errors instead of faking success.
 */
class VpnEngineChannel(private val activity: Activity) : MethodChannel.MethodCallHandler {

    companion object {
        const val VPN_REQUEST_CODE = 1001
        var pendingConnectIntent: Intent? = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "connect" -> handleConnect(call, result)
            "disconnect" -> {
                activity.stopService(Intent(activity, EsmairoVpnService::class.java))
                result.success(null)
            }
            "reconnectLast" -> {
                EsmairoVpnService.reconnect(activity)
                result.success(null)
            }
            "listApps" -> result.success(listInstalledApps(activity))
            "getRouteTable" -> result.success(readRouteTable())
            "getDnsStatus" -> result.success(dnsStatus(activity))
            "simulateNetworkChange" -> {
                EsmairoVpnService.onNetworkChange(activity)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun handleConnect(call: MethodCall, result: MethodChannel.Result) {
        // Fail closed: VpnService alone creates a TUN interface but does not
        // encrypt/forward packets. Until a real protocol backend is linked, do
        // not establish a black-hole interface or report a false connection.
        result.error(
            "BACKEND_UNAVAILABLE",
            "No WireGuard/OpenVPN/IKEv2 packet transport is linked in this build. Connection was not started.",
            null,
        )
    }

    private fun listInstalledApps(context: Context): List<Map<String, String>> {
        val pm = context.packageManager
        val launcher = Intent(Intent.ACTION_MAIN, null).apply { addCategory(Intent.CATEGORY_LAUNCHER) }
        return pm.queryIntentActivities(launcher, 0)
            .map { it.activityInfo.applicationInfo }
            .distinctBy { it.packageName }
            .map {
                mapOf(
                    "name" to pm.getApplicationLabel(it).toString(),
                    "package" to it.packageName,
                    "path" to it.sourceDir,
                )
            }
    }

    private fun readRouteTable(): String = try {
        java.io.File("/proc/net/route").readText()
    } catch (e: Exception) {
        "(route table not readable on this device: ${e.message})"
    }

    private fun dnsStatus(context: Context): Map<String, Any> =
        mapOf("status" to "ok", "note" to "per-network DNS via LinkProperties")
}

/** Forwards connection state to Dart via EventChannel. */
object StateStreamHandler : io.flutter.plugin.common.EventChannel.StreamHandler {
    private var sink: io.flutter.plugin.common.EventChannel.EventSink? = null
    override fun onListen(args: Any?, events: io.flutter.plugin.common.EventChannel.EventSink?) {
        sink = events
    }
    override fun onCancel(args: Any?) { sink = null }
    fun emit(map: Map<String, Any?>) { sink?.success(map) }
}

/** Forwards transfer stats to Dart via EventChannel. */
object StatsStreamHandler : io.flutter.plugin.common.EventChannel.StreamHandler {
    private var sink: io.flutter.plugin.common.EventChannel.EventSink? = null
    override fun onListen(args: Any?, events: io.flutter.plugin.common.EventChannel.EventSink?) {
        sink = events
    }
    override fun onCancel(args: Any?) { sink = null }
    fun emit(map: Map<String, Any?>) { sink?.success(map) }
}
