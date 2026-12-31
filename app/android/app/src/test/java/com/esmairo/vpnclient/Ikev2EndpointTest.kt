package com.esmairo.vpnclient

import org.junit.Assert.assertEquals
import org.junit.Assert.fail
import org.junit.Test

class Ikev2EndpointTest {
    @Test
    fun acceptsHostnamesAndNumericAddressesWithoutResolverFallback() {
        assertEquals(Ikev2Endpoint("vpn.example.com", 500), Ikev2EndpointParser.parse("vpn.example.com"))
        assertEquals(Ikev2Endpoint("192.0.2.10", 500), Ikev2EndpointParser.parse("192.0.2.10"))
        assertEquals(Ikev2Endpoint("vpn.example.com", 4500), Ikev2EndpointParser.parse("vpn.example.com:4500"))
        assertEquals(Ikev2Endpoint("2001:db8::1", 500), Ikev2EndpointParser.parse("2001:db8::1"))
        assertEquals(Ikev2Endpoint("2001:db8::1", 4500), Ikev2EndpointParser.parse("[2001:db8::1]:4500"))
    }

    @Test
    fun rejectsMalformedNumericInputAndPorts() {
        val invalid = listOf(
            "", "999.1.1.1", "999.1.1.1:500", "bad:host:name",
            "[2001:db8::1]tail", "[not-an-ip]:500", "host:bad",
            "host:0", "host:65536", ":500", "bad host", "host\nname",
        )
        for (value in invalid) {
            try {
                Ikev2EndpointParser.parse(value)
                fail("expected $value to be rejected")
            } catch (_: IllegalArgumentException) {
            }
        }
    }
}
