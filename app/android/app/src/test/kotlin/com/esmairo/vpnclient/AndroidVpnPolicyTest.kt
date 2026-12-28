package com.esmairo.vpnclient

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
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
    fun platformIkev2RestorationRequiresOwnedStateOnApi33() {
        assertTrue(PlatformIkev2StatePolicy.shouldRestoreOwnership(32, null))
        assertFalse(PlatformIkev2StatePolicy.shouldRestoreOwnership(33, null))
        assertFalse(
            PlatformIkev2StatePolicy.shouldRestoreOwnership(
                33,
                PlatformIkev2StatePolicy.DISCONNECTED,
            ),
        )
        assertTrue(
            PlatformIkev2StatePolicy.shouldRestoreOwnership(
                33,
                PlatformIkev2StatePolicy.CONNECTING,
            ),
        )
        assertTrue(
            PlatformIkev2StatePolicy.shouldRestoreOwnership(
                33,
                PlatformIkev2StatePolicy.CONNECTED,
            ),
        )
        assertTrue(
            PlatformIkev2StatePolicy.isTerminalFailure(
                33,
                PlatformIkev2StatePolicy.FAILED,
            ),
        )
    }

    @Test
    fun platformIkev2NetworkConfirmationUsesProfileStateWhenAvailable() {
        assertTrue(PlatformIkev2StatePolicy.canConfirmNetwork(32, null))
        assertFalse(
            PlatformIkev2StatePolicy.canConfirmNetwork(
                33,
                PlatformIkev2StatePolicy.CONNECTING,
            ),
        )
        assertTrue(
            PlatformIkev2StatePolicy.canConfirmNetwork(
                33,
                PlatformIkev2StatePolicy.CONNECTED,
            ),
        )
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
            "DEPENDENCY_MISSING",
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
    fun wireGuardAcceptsDualStackIpRulesAndRejectsMixedSplitSemantics() {
        val ipv4 = mapOf(
            "enabled" to true,
            "type" to "ipRange",
            "target" to "10.20.0.0/16",
            "route" to "vpn",
        )
        val ipv6 = mapOf(
            "enabled" to true,
            "type" to "ipRange",
            "target" to "2001:db8::1-2001:db8::ffff",
            "route" to "vpn",
        )
        assertNull(
            AndroidVpnPolicy.validateConnect(
                34,
                "wireguard",
                "split",
                automaticSettings,
                listOf(ipv4, ipv6),
            ),
        )
        val app = mapOf(
            "enabled" to true,
            "type" to "app",
            "target" to "com.example.browser",
            "route" to "vpn",
        )
        assertEquals(
            "CAPABILITY_UNAVAILABLE",
            AndroidVpnPolicy.validateConnect(
                34,
                "wireguard",
                "split",
                automaticSettings,
                listOf(ipv4, app),
            )?.code,
        )
        val conflictingDirect = mapOf(
            "enabled" to true,
            "type" to "ipRange",
            "target" to "10.20.1.0/24",
            "route" to "direct",
        )
        assertEquals(
            "CAPABILITY_UNAVAILABLE",
            AndroidVpnPolicy.validateConnect(
                34,
                "wireguard",
                "split",
                automaticSettings,
                listOf(ipv4, conflictingDirect),
            )?.code,
        )
    }

    @Test
    fun wireGuardIpPolicyIntersectsAndSubtractsRoutes() {
        assertEquals(
            "192.0.2.0/24",
            WireGuardIpPolicy.effectiveAllowedIps(
                "0.0.0.0/0",
                listOf("192.0.2.0-192.0.2.255"),
                "split",
            ),
        )
        assertEquals(
            "0.0.0.0/5, 8.0.0.0/7, 11.0.0.0/8, 12.0.0.0/6, " +
                "16.0.0.0/4, 32.0.0.0/3, 64.0.0.0/2, 128.0.0.0/1",
            WireGuardIpPolicy.effectiveAllowedIps(
                "0.0.0.0/0",
                listOf("10.0.0.0/8"),
                "full",
            ),
        )
        val dualStack = WireGuardIpPolicy.effectiveAllowedIps(
            "0.0.0.0/0, ::/0",
            listOf("10.0.0.0/8", "2001:db8::/32"),
            "split",
        )
        assertTrue(dualStack.contains("10.0.0.0/8"))
        assertTrue(dualStack.contains("/32"))
    }

    @Test
    fun wireGuardIpPolicyRejectsMalformedOrDisjointRoutes() {
        assertFalse(WireGuardIpPolicy.validateTargets(listOf("10.0.0.999/24")))
        assertFalse(WireGuardIpPolicy.validateTargets(listOf("2001:db8::/129")))
        assertThrows(IllegalArgumentException::class.java) {
            WireGuardIpPolicy.effectiveAllowedIps(
                "10.0.0.0/8",
                listOf("192.0.2.0/24"),
                "split",
            )
        }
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
    fun addressFamilySelectionIsFailClosed() {
        assertEquals(
            "INVALID_PROFILE",
            AndroidVpnPolicy.validateConnect(
                34,
                "wireguard",
                "full",
                automaticSettings + mapOf("ipv4" to false, "ipv6" to false),
                emptyList<Any>(),
            )?.code,
        )
        assertEquals(
            "CAPABILITY_UNAVAILABLE",
            AndroidVpnPolicy.validateConnect(
                34,
                "ikev2",
                "full",
                automaticSettings + mapOf("ipv4" to true, "ipv6" to false),
                emptyList<Any>(),
            )?.code,
        )
        assertEquals(
            "10.0.0.2/32",
            WireGuardIpPolicy.filterFamilies(
                "10.0.0.2/32, 2001:db8::2/128",
                ipv4 = true,
                ipv6 = false,
            ),
        )
        assertEquals(
            "2001:db8::/0",
            WireGuardIpPolicy.filterFamilies(
                "0.0.0.0/0, 2001:db8::/0",
                ipv4 = false,
                ipv6 = true,
            ),
        )
        assertThrows(IllegalArgumentException::class.java) {
            WireGuardIpPolicy.filterFamilies(
                "10.0.0.2/32",
                ipv4 = false,
                ipv6 = true,
            )
        }
    }

    @Test
    fun customDnsMustUseEnabledAddressFamilies() {
        val failure = AndroidVpnPolicy.validateConnect(
            34,
            "wireguard",
            "full",
            automaticSettings + mapOf(
                "dnsMode" to "custom",
                "customDns" to listOf("2001:4860:4860::8888"),
                "ipv4" to true,
                "ipv6" to false,
            ),
            emptyList<Any>(),
        )
        assertEquals("INVALID_PROFILE", failure?.code)
    }

    @Test
    fun systemLockdownEnablesProtectedFullTunnelOnly() {
        assertNull(
            AndroidVpnPolicy.validateConnect(
                34,
                "wireguard",
                "full",
                automaticSettings + ("killSwitchMode" to "strict"),
                emptyList<Any>(),
                platformLockdown = true,
            ),
        )
        val directRule = mapOf(
            "type" to "ipRange",
            "target" to "198.51.100.0/24",
            "route" to "direct",
            "enabled" to true,
        )
        assertEquals(
            "CAPABILITY_UNAVAILABLE",
            AndroidVpnPolicy.validateConnect(
                34,
                "wireguard",
                "full",
                automaticSettings + ("killSwitchMode" to "strict"),
                listOf(directRule),
                platformLockdown = true,
            )?.code,
        )
        assertTrue(
            WireGuardIpPolicy.coversDefaultRoute(
                "0.0.0.0/0, 2001:db8::/32",
                32,
            ),
        )
        assertFalse(
            WireGuardIpPolicy.coversDefaultRoute(
                "10.0.0.0/8, 2001:db8::/32",
                32,
            ),
        )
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

    @Test
    fun openVpnRequiresExternalEngineAndFullProfileOwnedPolicy() {
        assertEquals(
            "DEPENDENCY_MISSING",
            AndroidVpnPolicy.validateConnect(
                34,
                "openvpn",
                "full",
                automaticSettings,
                emptyList<Any>(),
                openVpnAvailable = false,
            )?.code,
        )
        assertEquals(
            "UNSUPPORTED_ROUTING_MODE",
            AndroidVpnPolicy.validateConnect(
                34,
                "openvpn",
                "split",
                automaticSettings,
                emptyList<Any>(),
                openVpnAvailable = true,
            )?.code,
        )
        assertEquals(
            "CAPABILITY_UNAVAILABLE",
            AndroidVpnPolicy.validateConnect(
                34,
                "openvpn",
                "full",
                automaticSettings + ("dnsMode" to "custom"),
                emptyList<Any>(),
                openVpnAvailable = true,
            )?.code,
        )
        assertNull(
            AndroidVpnPolicy.validateConnect(
                34,
                "openvpn",
                "full",
                automaticSettings + ("ipv4" to true, "ipv6" to true),
                emptyList<Any>(),
                openVpnAvailable = true,
            ),
        )
    }

    @Test
    fun externalOpenVpnRejectsEsmairoOwnedAlwaysOnLockdown() {
        assertEquals(
            "CAPABILITY_UNAVAILABLE",
            AndroidVpnPolicy.validateConnect(
                34,
                "openvpn",
                "full",
                automaticSettings,
                emptyList<Any>(),
                platformLockdown = true,
                openVpnAvailable = true,
            )?.code,
        )
    }
}
