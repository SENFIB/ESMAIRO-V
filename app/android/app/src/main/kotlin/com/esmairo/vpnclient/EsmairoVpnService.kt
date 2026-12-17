package com.esmairo.vpnclient

import android.content.Context
import android.content.Intent
import android.net.VpnService

/** Fail closed until a real, verified VPN transport is integrated. */
class EsmairoVpnService : VpnService() {
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        StateStreamHandler.emit(mapOf(
            "status" to "error",
            "errorMessage" to "VPN transport is not implemented; no tunnel was started."
        ))
        stopSelf(startId)
        return START_NOT_STICKY
    }

    companion object {
        fun reconnect(context: Context) = Unit
        fun onNetworkChange(context: Context) = Unit
    }
}
