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
 *
 * The official service replays its current status when a callback is registered.
 * A replay is a baseline, not proof of a new ESMAIRO V attempt. An explicit
 * attempt boundary separates that replay from callbacks produced by startVPN.
 * Callback epochs also reject work queued before the boundary, even when its
 * runnable runs afterwards on the main thread.
 */
class OpenVpnStatusTracker {
    private var registration = 0L
    private var attemptEpoch = 0L
    private var baselineReceived = false
    private var baselineUuid: String? = null
    private var attemptReceived = false
    private var attemptUuid: String? = null
    private var attemptBoundary = false

    @Synchronized
    fun reset() {
        registration++
        attemptEpoch++
        baselineReceived = false
        baselineUuid = null
        attemptBoundary = false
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

    /** Captured when a Binder callback arrives, before it is posted to main. */
    @Synchronized
    fun currentEpoch(): Long = attemptEpoch

    /**
     * Starts a new attempt and invalidates callbacks captured before this call.
     * The previous baseline is retained so an in-flight replay of that profile
     * cannot be mistaken for the new inline profile (which has a fresh UUID).
     */
    @Synchronized
    fun beginAttempt(): Long {
        attemptEpoch++
        attemptBoundary = true
        clearAttempt()
        return attemptEpoch
    }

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
        callbackEpoch: Long = attemptEpoch,
    ): OpenVpnStatusDisposition {
        if (this.registration != registration || callbackEpoch != attemptEpoch) {
            return OpenVpnStatusDisposition.IGNORE
        }
        if (!attemptBoundary) {
            if (!baselineReceived) {
                baselineReceived = true
                baselineUuid = uuid
                return OpenVpnStatusDisposition.STALE
            }
            if (uuid == baselineUuid) return OpenVpnStatusDisposition.STALE
            if (!attemptAccepted) return OpenVpnStatusDisposition.IGNORE
            return acceptAttempt(uuid)
        }

        // The engine posts callbacks to the main thread. startVPN returns before
        // that queue runs, so a successful start has already set attemptAccepted.
        // A failed/cancelled attempt remains fail-closed here.
        if (!attemptAccepted) return OpenVpnStatusDisposition.IGNORE
        if (!attemptReceived && uuid != null && uuid == baselineUuid) {
            return OpenVpnStatusDisposition.STALE
        }
        if (uuid == null) {
            // Early upstream states can have no UUID yet. Do not turn the later
            // assignment of the real UUID into a different-profile failure.
            // A null replay of an identified previous profile is not evidence.
            if (!attemptReceived && baselineUuid != null) {
                return OpenVpnStatusDisposition.IGNORE
            }
            if (attemptReceived && attemptUuid != null) {
                return OpenVpnStatusDisposition.IGNORE
            }
            attemptReceived = true
            return OpenVpnStatusDisposition.ACCEPT
        }
        return acceptAttempt(uuid)
    }

    private fun acceptAttempt(uuid: String?): OpenVpnStatusDisposition {
        if (!attemptReceived || attemptUuid == null) {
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
