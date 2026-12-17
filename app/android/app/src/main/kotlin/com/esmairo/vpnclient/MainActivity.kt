package com.esmairo.vpnclient

import android.app.Activity
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private lateinit var vpnChannel: VpnEngineChannel
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        vpnChannel = VpnEngineChannel(this)
        MethodChannel(messenger, "esmairo_v/vpn").setMethodCallHandler(vpnChannel)
        EventChannel(messenger, "esmairo_v/vpn/state").setStreamHandler(StateStreamHandler)
        EventChannel(messenger, "esmairo_v/vpn/stats").setStreamHandler(StatsStreamHandler)
    }
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == VpnEngineChannel.VPN_REQUEST_CODE && ::vpnChannel.isInitialized) {
            vpnChannel.onVpnConsent(resultCode == Activity.RESULT_OK)
        }
    }
}
