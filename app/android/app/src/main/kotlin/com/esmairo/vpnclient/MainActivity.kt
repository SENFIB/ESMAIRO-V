package com.esmairo.vpnclient

import android.app.Activity
import android.content.Context
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val METHOD_CHANNEL = "esmairo_v/vpn"
    private val STATE_CHANNEL = "esmairo_v/vpn/state"
    private val STATS_CHANNEL = "esmairo_v/vpn/stats"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler(VpnEngineChannel(this))

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, STATE_CHANNEL)
            .setStreamHandler(StateStreamHandler)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, STATS_CHANNEL)
            .setStreamHandler(StatsStreamHandler)
    }

    companion object {
        fun startVpn(context: Context, intent: Intent) {
            if (intent.getStringExtra(VpnEngineChannel.EXTRA_ENGINE) == "ikev2") {
                // IKEv2 uses strongSwan's own Charon VpnService. Do not also
                // start (or start a blackhole for) the WireGuard service.
                Ikev2Engine.start(context, intent.getStringExtra(EsmairoVpnService.EXTRA_REQUEST_JSON) ?: "")
            } else {
                context.startForegroundService(intent)
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == VpnEngineChannel.VPN_REQUEST_CODE) {
            val intent = VpnEngineChannel.pendingConnectIntent
            val cancelled = VpnEngineChannel.pendingConnectCancelled
            VpnEngineChannel.pendingConnectIntent = null
            VpnEngineChannel.pendingConnectCancelled = false
            if (cancelled) {
                StateStreamHandler.emit(mapOf("status" to "disconnected"))
                return
            }
            if (resultCode == Activity.RESULT_OK && intent != null) {
                try {
                    startVpn(this, intent)
                } catch (e: Exception) {
                    StateStreamHandler.emit(mapOf(
                        "status" to "error",
                        "errorMessage" to "Could not start VPN service: ${e.message}",
                        "activeProtocol" to VpnEngineChannel.pendingProtocol,
                    ))
                }
            } else {
                StateStreamHandler.emit(mapOf(
                    "status" to "error",
                    "errorMessage" to if (resultCode == Activity.RESULT_OK) {
                        "The VPN connection request expired; please try again"
                    } else {
                        "Android VPN permission was denied"
                    },
                    "activeProtocol" to VpnEngineChannel.pendingProtocol,
                ))
            }
        }
    }
}
