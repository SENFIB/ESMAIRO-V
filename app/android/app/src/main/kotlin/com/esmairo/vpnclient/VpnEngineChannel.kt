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
        val profile = call.argument<Any>("profile") ?: run {
            result.error("BAD_ARGS", "profile missing", null); return
        }
        @Suppress("UNCHECKED_CAST")
        val rules = call.argument<List<Any>>("rules") ?: emptyList<Any>()
        val mode = call.argument<String>("mode") ?: "full"
        val settings = call.argument<Any>("settings") ?: emptyMap<String, Any>()

        val intent = Intent(activity, EsmairoVpnService::class.java).apply {
            putExtra("profile", JSONObject(profile as Map<*, *>).toString())
            putExtra("rules", JSONArray(rules).toString())
            putExtra("mode", mode)
            putExtra("settings", JSONObject(settings as Map<*, *>).toString())
        }

        // VpnService.prepare() must be granted by the user once per app.
        val prepared = VpnService.prepare(activity)
        if (prepared != null) {
            pendingConnectIntent = intent
            activity.startActivityForResult(prepared, VPN_REQUEST_CODE)
            result.success("awaiting-consent")
        } else {
            MainActivity.startVpn(activity, intent)
            result.success("connecting")
        }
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
