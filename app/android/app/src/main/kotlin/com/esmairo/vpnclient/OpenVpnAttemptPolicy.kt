package com.esmairo.vpnclient

/** Framework-free lifecycle decisions for the external OpenVPN adapter. */
object OpenVpnAttemptPolicy {
    fun canConnect(attemptActive: Boolean): Boolean = !attemptActive

    /**
     * The external API's disconnect method is global to that application. Call
     * it only for an attempt whose inline profile was accepted by startVPN and
     * which has not already been asked to disconnect.
     */
    fun shouldDisconnectRemote(
        attemptActive: Boolean,
        remoteStartAccepted: Boolean,
        disconnectRequested: Boolean,
    ): Boolean = attemptActive && remoteStartAccepted && !disconnectRequested
}

enum class OpenVpnStatusDisposition {
    ACCEPT,
    IGNORE,
    STALE,
    PROFILE_CHANGED,
}

/**
 * Tracks the application-wide status stream without Android framework APIs.
 * The official service replays its current status on callback registration;
 * that replay is a baseline, not proof of a new ESMAIRO V attempt.
 */
class OpenVpnStatusTracker {
    private var registration = 0L
    private var baselineReceived = false
    private var baselineUuid: String? = null
    private var attemptReceived = false
    private var attemptUuid: String? = null

    @Synchronized
    fun reset() {
        registration++
        baselineReceived = false
        baselineUuid = null
        clearAttempt()
    }

    @Synchronized
    fun newRegistration(): Long = ++registration

    /** Reject queued callbacks without forgetting the current attempt UUID. */
    @Synchronized
    fun invalidate() {
        registration++
    }

    @Synchronized
    fun isCurrent(registration: Long): Boolean = this.registration == registration

    @Synchronized
    fun clearAttempt() {
        attemptReceived = false
        attemptUuid = null
    }

    @Synchronized
    fun status(
        registration: Long,
        uuid: String?,
        attemptAccepted: Boolean,
    ): OpenVpnStatusDisposition {
        if (this.registration != registration) return OpenVpnStatusDisposition.IGNORE
        if (!baselineReceived) {
            baselineReceived = true
            baselineUuid = uuid
            return OpenVpnStatusDisposition.STALE
        }
        if (uuid == baselineUuid) return OpenVpnStatusDisposition.STALE
        if (!attemptAccepted) return OpenVpnStatusDisposition.IGNORE
        if (!attemptReceived) {
            attemptReceived = true
            attemptUuid = uuid
            return OpenVpnStatusDisposition.ACCEPT
        }
        return if (uuid == attemptUuid) {
            OpenVpnStatusDisposition.ACCEPT
        } else {
            OpenVpnStatusDisposition.PROFILE_CHANGED
        }
    }
}
