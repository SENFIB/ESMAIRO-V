package com.esmairo.vpnclient

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.net.InetAddress

class RoutePlannerTest {
    private fun network(value: String): IpNetwork = IpRules.parseNetwork(value)
        ?: throw AssertionError("invalid test network $value")

    private fun rule(
        type: String = "ipRange",
        target: String,
        route: String,
        priority: Int = 100,
        enabled: Boolean = true,
    ) = NativeRule(type, target, route, priority, enabled)

    private fun plan(
        mode: String = "full",
        allowed: String = "0.0.0.0/0",
        rules: List<NativeRule> = emptyList(),
        ipv4: Boolean = true,
        ipv6: Boolean = false,
        dns: List<InetAddress> = emptyList(),
        dnsLeakProtection: Boolean = false,
        killSwitch: Boolean = false,
    ): PlannedConnection {
        val base = allowed.split(',').map { network(it.trim()) }
        return RoutePlanner.plan(
            mode = mode,
            baseRoutes = base,
            rules = rules,
            dnsServers = dns,
            dnsLeakProtection = dnsLeakProtection,
            ipv4 = ipv4,
            ipv6 = ipv6,
            killSwitch = killSwitch,
            singlePeer = true,
        )
    }

    private fun covered(routes: List<IpNetwork>, address: String): Boolean {
        val host = IpRules.parseNumeric(address) ?: throw AssertionError(address)
        val prefix = IpNetwork(host, if (host.address.size == 4) 32 else 128)
        return routes.any { it.contains(prefix) }
    }

    @Test
    fun numericParserNeverAcceptsMalformedAddresses() {
        assertNull(IpRules.parseNumeric("999.1.1.1"))
        assertNull(IpRules.parseNumeric("1.2.3.4.example"))
        assertNull(IpRules.parseNumeric("2001:db8::1%eth0"))
        assertNull(IpRules.parseNumeric("1.2.3.4/24"))
        assertEquals("192.0.2.1", IpRules.parseNumeric("192.0.2.1")?.hostAddress)
        assertEquals(16, IpRules.parseNumeric("::ffff:192.0.2.1")?.address?.size)
        assertEquals(
            IpRules.parseNumeric("2001:db8::1")?.address?.toList(),
            IpRules.parseNumeric("2001:0db8:0:0:0:0:0:1")?.address?.toList(),
        )
    }

    @Test
    fun rangeSummaryHasExactBoundaries() {
        val prefixes = IpRules.parseRange("10.0.0.3-10.0.0.10")!!
        for (lastOctet in 1..12) {
            val address = "10.0.0.$lastOctet"
            val expected = lastOctet in 3..10
            assertEquals("coverage for $address", expected, covered(prefixes, address))
        }
    }

    @Test
    fun networkContainsHostsAndMoreSpecificSubnets() {
        val base = network("10.0.0.0/8")
        assertTrue(base.contains(network("10.1.2.3/32")))
        assertTrue(base.contains(network("10.20.0.0/16")))
        assertFalse(base.contains(network("11.0.0.0/8")))
        assertFalse(network("10.20.0.0/16").contains(network("10.0.0.0/8")))
    }

    @Test
    fun fullTunnelCompilesDirectIpv4Exception() {
        val result = plan(rules = listOf(rule(target = "192.168.1.0/24", route = "direct")))
        assertFalse(covered(result.routes, "192.168.1.1"))
        assertFalse(covered(result.routes, "192.168.1.255"))
        assertTrue(covered(result.routes, "192.168.2.1"))
        assertTrue(covered(result.routes, "10.0.0.1"))
    }

    @Test
    fun splitTunnelCompilesOnlySelectedIpv6Routes() {
        val result = plan(
            mode = "split",
            allowed = "2001:db8::/32,2001:db9::/32",
            ipv4 = false,
            ipv6 = true,
            rules = listOf(rule(target = "2001:db8::/48", route = "vpn")),
        )
        assertTrue(covered(result.routes, "2001:db8::1"))
        assertFalse(covered(result.routes, "2001:db9::1"))
    }

    @Test
    fun fullTunnelCompilesDirectIpv6Exception() {
        val result = plan(
            allowed = "::/0",
            ipv4 = false,
            ipv6 = true,
            rules = listOf(rule(target = "2001:db8::/32", route = "direct")),
        )
        assertFalse(covered(result.routes, "2001:db8::1"))
        assertTrue(covered(result.routes, "2001:db9::1"))
    }

    @Test
    fun priorityAndDeclarationOrderMatchPureResolver() {
        val directFirst = listOf(
            rule(target = "10.1.0.0/16", route = "direct"),
            rule(target = "10.1.0.0/16", route = "vpn"),
        )
        val vpnFirst = directFirst.reversed()
        assertFalse(covered(plan(rules = directFirst).routes, "10.1.2.3"))
        assertTrue(covered(plan(rules = vpnFirst).routes, "10.1.2.3"))

        val higherVpn = listOf(
            rule(target = "10.1.0.0/16", route = "direct", priority = 10),
            rule(target = "10.1.0.0/16", route = "vpn", priority = 20),
        )
        assertTrue(covered(plan(rules = higherVpn).routes, "10.1.2.3"))
    }

    @Test
    fun appSplitUsesAllowedAndDisallowedApplications() {
        val result = plan(
            mode = "split",
            rules = listOf(
                rule(type = "app", target = "com.selected.app", route = "vpn"),
                rule(type = "app", target = "com.blocked.app", route = "direct"),
            ),
        )
        assertEquals(setOf("com.selected.app"), result.allowedApps)
        assertEquals(setOf("com.blocked.app"), result.disallowedApps)
        assertTrue(covered(result.routes, "203.0.113.1"))
    }

    @Test
    fun disabledFamilyDoesNotLeaveIpv6Routes() {
        val result = plan(
            allowed = "0.0.0.0/0,::/0",
            ipv4 = true,
            ipv6 = false,
            rules = listOf(rule(target = "2001:db8::/32", route = "direct")),
        )
        assertTrue(result.routes.isNotEmpty())
        assertTrue(result.routes.all { it.isIpv4 })
    }

    @Test
    fun unsupportedCombinationsAndUnsafeSecuritySettingsFailClosed() {
        try {
            plan(mode = "split", rules = listOf(rule(type = "domain", target = "example.com", route = "vpn")))
            fail("domain rule should be rejected")
        } catch (_: IllegalArgumentException) {
        }
        try {
            plan(rules = listOf(
                rule(type = "app", target = "com.example", route = "vpn"),
                rule(target = "10.0.0.0/8", route = "direct"),
            ))
            fail("mixed dimensions should be rejected")
        } catch (_: IllegalArgumentException) {
        }
        try {
            plan(mode = "split", rules = listOf(rule(target = "10.0.0.0/8", route = "vpn")), killSwitch = true)
            fail("split Kill Switch should be rejected")
        } catch (_: IllegalArgumentException) {
        }
        try {
            plan(dnsLeakProtection = true)
            fail("DNS leak protection without Kill Switch should be rejected")
        } catch (_: IllegalArgumentException) {
        }
        try {
            plan(rules = listOf(rule(target = "999.1.1.1", route = "vpn")))
            fail("malformed numeric input should be rejected")
        } catch (_: IllegalArgumentException) {
        }
    }
}
