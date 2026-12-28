package com.esmairo.vpnclient

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class OpenVpnAttemptPolicyTest {
    @Test
    fun duplicateConnectIsRejectedOnlyWhileAnAttemptIsActive() {
        assertFalse(OpenVpnAttemptPolicy.canConnect(attemptActive = true))
        assertTrue(OpenVpnAttemptPolicy.canConnect(attemptActive = false))
    }

    @Test
    fun remoteCleanupRequiresAnAcceptedStart() {
        assertFalse(
            OpenVpnAttemptPolicy.shouldDisconnectRemote(
                attemptActive = true,
                remoteStartAccepted = false,
                disconnectRequested = false,
            ),
        )
        assertTrue(
            OpenVpnAttemptPolicy.shouldDisconnectRemote(
                attemptActive = true,
                remoteStartAccepted = true,
                disconnectRequested = false,
            ),
        )
    }

    @Test
    fun terminalOrDisconnectingAttemptsNeverRepeatGlobalCleanup() {
        assertFalse(
            OpenVpnAttemptPolicy.shouldDisconnectRemote(
                attemptActive = false,
                remoteStartAccepted = true,
                disconnectRequested = false,
            ),
        )
        assertFalse(
            OpenVpnAttemptPolicy.shouldDisconnectRemote(
                attemptActive = true,
                remoteStartAccepted = true,
                disconnectRequested = true,
            ),
        )
    }
}
