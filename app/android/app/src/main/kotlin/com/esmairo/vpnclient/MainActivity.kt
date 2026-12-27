package com.esmairo.vpnclient

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private lateinit var vpnChannel: VpnEngineChannel

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        vpnChannel = VpnEngineChannel(this)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "esmairo_v/vpn",
        ).setMethodCallHandler(vpnChannel)
        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "esmairo_v/vpn/state",
        ).setStreamHandler(StateStreamHandler)
        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "esmairo_v/vpn/stats",
        ).setStreamHandler(StatsStreamHandler)
    }

    override fun onDestroy() {
        if (::vpnChannel.isInitialized && isFinishing) {
            vpnChannel.close()
        }
        super.onDestroy()
    }

    @Deprecated("Deprecated by Android; retained for VPN consent results")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (::vpnChannel.isInitialized) {
            vpnChannel.onActivityResult(requestCode, resultCode)
        }
    }
}
