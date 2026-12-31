package com.esmairo.vpnclient

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.strongswan.android.data.VpnProfile

class Ikev2ApplicationRulesTest {
    @Test
    fun splitPlanDoesNotAdmitDirectApplications() {
        val plan = PlannedConnection(
            routes = emptyList(),
            allowedApps = setOf("com.example.vpn"),
            disallowedApps = setOf("com.example.direct"),
        )

        val selection = selectIkev2Applications(plan)

        assertEquals(VpnProfile.SelectedAppsHandling.SELECTED_APPS_ONLY, selection.handling)
        assertEquals(setOf("com.example.vpn"), selection.apps)
        assertFalse("com.example.direct" in selection.apps)
    }

    @Test
    fun fullPlanExcludesOnlyDirectApplications() {
        val plan = PlannedConnection(
            routes = emptyList(),
            allowedApps = emptySet(),
            disallowedApps = setOf("com.example.direct"),
        )

        val selection = selectIkev2Applications(plan)

        assertEquals(VpnProfile.SelectedAppsHandling.SELECTED_APPS_EXCLUDE, selection.handling)
        assertEquals(setOf("com.example.direct"), selection.apps)
    }

    @Test
    fun noApplicationRulesLeaveApplicationHandlingDisabled() {
        val selection = selectIkev2Applications(
            PlannedConnection(routes = emptyList(), allowedApps = emptySet(), disallowedApps = emptySet()),
        )

        assertEquals(VpnProfile.SelectedAppsHandling.SELECTED_APPS_DISABLE, selection.handling)
        assertTrue(selection.apps.isEmpty())
    }
}
