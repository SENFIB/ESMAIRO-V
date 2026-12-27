package com.esmairo.vpnclient

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AndroidVpnPolicyTest {
    private val automaticSettings = mapOf(
        "dnsMode" to "automatic",
        "dnsLeakProtection" to false,
        "killSwitchMode" to "disabled",
    )

    @Test
    fun api26Through29AdvertiseWireGuardButNotPlatformIkev2() {
        assertEquals(listOf("wireguard"), AndroidVpnPolicy.protocols(26))
        assertEquals(listOf("wireguard"), AndroidVpnPolicy.protocols(29))
        assertEquals(listOf("wireguard", "ikev2"), AndroidVpnPolicy.protocols(30))
    }

    @Test
    fun supportedFullTunnelPolicyIsAccepted() {
        assertNull(
            AndroidVpnPolicy.validateConnect(
                30,
                "ikev2",
                "full",
                automaticSettings,
                emptyList<Any>(),
            ),
        )
    }

    @Test
    fun unavailableApiIsRejected() {
        assertEquals(
            "ENGINE_NOT_AVAILABLE",
            AndroidVpnPolicy.validateConnect(
                29,
                "ikev2",
                "full",
                automaticSettings,
                emptyList<Any>(),
            )?.code,
        )
    }

    @Test
    fun unsupportedProtocolAndSplitModeAreRejected() {
        assertEquals(
            "ENGINE_NOT_AVAILABLE",
            AndroidVpnPolicy.validateConnect(
                34,
                "openvpn",
                "full",
                automaticSettings,
                emptyList<Any>(),
            )?.code,
        )
        assertEquals(
            "UNSUPPORTED_ROUTING_MODE",
            AndroidVpnPolicy.validateConnect(
                34,
                "ikev2",
                "split",
                automaticSettings,
                emptyList<Any>(),
            )?.code,
        )
    }

    @Test
    fun directRuleCannotBeSilentlyIgnored() {
        val rules = listOf(
            mapOf(
                "enabled" to true,
                "type" to "domain",
                "target" to "example.com",
                "route" to "direct",
            ),
        )
        assertEquals(
            "CAPABILITY_UNAVAILABLE",
            AndroidVpnPolicy.validateConnect(
                34,
                "ikev2",
                "full",
                automaticSettings,
                rules,
            )?.code,
        )
    }

    @Test
    fun disabledRuleAndRedundantVpnRuleAreAccepted() {
        val rules = listOf(
            mapOf("enabled" to false, "route" to "direct"),
            mapOf("enabled" to true, "route" to "vpn"),
        )
        assertNull(
            AndroidVpnPolicy.validateConnect(
                34,
                "ikev2",
                "full",
                automaticSettings,
                rules,
            ),
        )
    }

    @Test
    fun wireGuardAcceptsAppRulesAndRejectsDomainRules() {
        val appRule = listOf(
            mapOf(
                "enabled" to true,
                "type" to "app",
                "target" to "com.example.browser",
                "route" to "vpn",
            ),
        )
        assertNull(
            AndroidVpnPolicy.validateConnect(
                26,
                "wireguard",
                "split",
                automaticSettings,
                appRule,
            ),
        )
        val domainRule = listOf(
            mapOf(
                "enabled" to true,
                "type" to "domain",
                "route" to "vpn",
            ),
        )
        assertEquals(
            "CAPABILITY_UNAVAILABLE",
            AndroidVpnPolicy.validateConnect(
                26,
                "wireguard",
                "split",
                automaticSettings,
                domainRule,
            )?.code,
        )
    }

    @Test
    fun wireGuardAcceptsFullAndBypassApplicationExceptions() {
        val directApp = listOf(
            mapOf(
                "enabled" to true,
                "type" to "app",
                "target" to "com.example.direct",
                "route" to "direct",
            ),
        )
        assertNull(
            AndroidVpnPolicy.validateConnect(
                34,
                "wireguard",
                "full",
                automaticSettings,
                directApp,
            ),
        )
        assertNull(
            AndroidVpnPolicy.validateConnect(
                34,
                "wireguard",
                "bypass",
                automaticSettings,
                directApp,
            ),
        )
    }

    @Test
    fun wireGuardRejectsInvalidModeAndPackageName() {
        val validApp = listOf(
            mapOf(
                "enabled" to true,
                "type" to "app",
                "target" to "com.example.browser",
                "route" to "vpn",
            ),
        )
        assertEquals(
            "UNSUPPORTED_ROUTING_MODE",
            AndroidVpnPolicy.validateConnect(
                34,
                "wireguard",
                "unknown",
                automaticSettings,
                validApp,
            )?.code,
        )
        val injectedTarget = listOf(
            mapOf(
                "enabled" to true,
                "type" to "app",
                "target" to "com.example.app\nDNS = 127.0.0.1",
                "route" to "vpn",
            ),
        )
        assertEquals(
            "INVALID_PROFILE",
            AndroidVpnPolicy.validateConnect(
                34,
                "wireguard",
                "split",
                automaticSettings,
                injectedTarget,
            )?.code,
        )
    }

    @Test
    fun wireGuardReconnectPolicyIsBoundedAndBacksOff() {
        assertTrue(WireGuardReconnectPolicy.shouldRestart(1))
        assertTrue(WireGuardReconnectPolicy.shouldRestart(3))
        assertFalse(WireGuardReconnectPolicy.shouldRestart(0))
        assertFalse(WireGuardReconnectPolicy.shouldRestart(4))
        assertEquals(1_000L, WireGuardReconnectPolicy.restartDelayMillis(1))
        assertEquals(2_000L, WireGuardReconnectPolicy.restartDelayMillis(2))
        assertEquals(4_000L, WireGuardReconnectPolicy.restartDelayMillis(3))
    }

    @Test
    fun wireGuardHandshakeMustBelongToCurrentAttempt() {
        assertFalse(WireGuardReconnectPolicy.handshakeBelongsToAttempt(9_999L, 10_000L))
        assertTrue(WireGuardReconnectPolicy.handshakeBelongsToAttempt(10_000L, 10_000L))
        assertTrue(WireGuardReconnectPolicy.handshakeBelongsToAttempt(10_001L, 10_000L))
        assertFalse(WireGuardReconnectPolicy.handshakeBelongsToAttempt(10_001L, 0L))
    }

    @Test
    fun unsupportedProtectionRequestsAreRejected() {
        assertEquals(
            "CAPABILITY_UNAVAILABLE",
            AndroidVpnPolicy.validateConnect(
                34,
                "ikev2",
                "full",
                automaticSettings + ("killSwitchMode" to "strict"),
                emptyList<Any>(),
            )?.code,
        )
        assertEquals(
            "CAPABILITY_UNAVAILABLE",
            AndroidVpnPolicy.validateConnect(
                34,
                "ikev2",
                "full",
                automaticSettings + ("dnsLeakProtection" to true),
                emptyList<Any>(),
            )?.code,
        )
        assertEquals(
            "CAPABILITY_UNAVAILABLE",
            AndroidVpnPolicy.validateConnect(
                34,
                "ikev2",
                "full",
                automaticSettings + ("dnsMode" to "custom"),
                emptyList<Any>(),
            )?.code,
        )
    }
}
