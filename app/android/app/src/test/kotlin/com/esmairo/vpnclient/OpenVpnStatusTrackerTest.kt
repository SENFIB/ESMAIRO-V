package com.esmairo.vpnclient

import org.junit.Assert.assertEquals
import org.junit.Test

class OpenVpnStatusTrackerTest {
    @Test
    fun replayedBaselineAndPreStartStatusesCannotAdvanceAnAttempt() {
        val tracker = OpenVpnStatusTracker()
        val registration = tracker.newRegistration()

        assertEquals(
            OpenVpnStatusDisposition.STALE,
            tracker.status(registration, "pre-existing", attemptAccepted = true),
        )
        assertEquals(
            OpenVpnStatusDisposition.STALE,
            tracker.status(registration, "pre-existing", attemptAccepted = true),
        )
        assertEquals(
            OpenVpnStatusDisposition.IGNORE,
            tracker.status(registration, "new-attempt", attemptAccepted = false),
        )
        assertEquals(
            OpenVpnStatusDisposition.ACCEPT,
            tracker.status(registration, "new-attempt", attemptAccepted = true),
        )
    }

    @Test
    fun aDifferentProfileInvalidatesOwnership() {
        val tracker = OpenVpnStatusTracker()
        val registration = tracker.newRegistration()
        tracker.status(registration, "pre-existing", attemptAccepted = true)
        tracker.status(registration, "new-attempt", attemptAccepted = true)

        assertEquals(
            OpenVpnStatusDisposition.PROFILE_CHANGED,
            tracker.status(registration, "another-profile", attemptAccepted = true),
        )
    }

    @Test
    fun reRegistrationPreservesAttemptIdentityButInvalidatesOldCallbacks() {
        val tracker = OpenVpnStatusTracker()
        val firstRegistration = tracker.newRegistration()
        tracker.status(firstRegistration, "pre-existing", attemptAccepted = true)
        tracker.status(firstRegistration, "new-attempt", attemptAccepted = true)

        val secondRegistration = tracker.newRegistration()
        assertEquals(
            OpenVpnStatusDisposition.ACCEPT,
            tracker.status(secondRegistration, "new-attempt", attemptAccepted = true),
        )
        assertEquals(
            OpenVpnStatusDisposition.IGNORE,
            tracker.status(firstRegistration, "new-attempt", attemptAccepted = true),
        )
    }

    @Test
    fun unknownUuidsDoNotBecomeConnectedProof() {
        val tracker = OpenVpnStatusTracker()
        val registration = tracker.newRegistration()

        assertEquals(
            OpenVpnStatusDisposition.STALE,
            tracker.status(registration, null, attemptAccepted = true),
        )
        assertEquals(
            OpenVpnStatusDisposition.STALE,
            tracker.status(registration, null, attemptAccepted = true),
        )
        assertEquals(
            OpenVpnStatusDisposition.ACCEPT,
            tracker.status(registration, "identified-profile", attemptAccepted = true),
        )
    }

    @Test
    fun resetRequiresANewBaseline() {
        val tracker = OpenVpnStatusTracker()
        val firstRegistration = tracker.newRegistration()
        tracker.status(firstRegistration, "old-profile", attemptAccepted = true)

        tracker.reset()
        val secondRegistration = tracker.newRegistration()
        assertEquals(
            OpenVpnStatusDisposition.STALE,
            tracker.status(secondRegistration, "current-profile", attemptAccepted = true),
        )
        assertEquals(
            OpenVpnStatusDisposition.IGNORE,
            tracker.status(firstRegistration, "current-profile", attemptAccepted = true),
        )
    }
}
