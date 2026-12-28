package com.esmairo.vpnclient

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

class OpenVpnConfigBuilderTest {
    @Test
    fun `inline credentials are rebuilt only in the ephemeral payload`() {
        val profile = mapOf(
            "username" to "alice",
            "openvpn" to mapOf(
                "configText" to "client\nremote vpn.example.test\nauth-user-pass\nremote-cert-tls server",
                "authUserPass" to true,
                "hasPrivateKey" to true,
            ),
        )
        val credentials = mapOf(
            "password" to "secret-password",
            "openvpnPrivateKey" to "PRIVATE KEY MATERIAL",
        )

        val built = OpenVpnConfigBuilder.build(profile, credentials)

        assertTrue(built.contains("<auth-user-pass>\nalice\nsecret-password\n</auth-user-pass>"))
        assertTrue(built.contains("<key>\nPRIVATE KEY MATERIAL\n</key>"))
        assertFalse((profile["openvpn"] as Map<*, *>)["configText"].toString().contains("secret-password"))
    }

    @Test
    fun `missing secret fails closed`() {
        val profile = mapOf(
            "openvpn" to mapOf(
                "configText" to "client\nremote vpn.example.test",
                "hasTlsCryptKey" to true,
            ),
        )
        try {
            OpenVpnConfigBuilder.build(profile, emptyMap<String, String>())
            fail("missing TLS key must be rejected")
        } catch (expected: IllegalArgumentException) {
            assertTrue(expected.message.orEmpty().contains("tls-crypt"))
        }
    }

    @Test
    fun `line breaks in credentials are rejected`() {
        val profile = mapOf(
            "username" to "alice",
            "openvpn" to mapOf(
                "configText" to "client\nremote vpn.example.test\nauth-user-pass",
                "authUserPass" to true,
            ),
        )
        try {
            OpenVpnConfigBuilder.build(profile, mapOf("password" to "bad\nroute 0.0.0.0"))
            fail("credential injection must be rejected")
        } catch (expected: IllegalArgumentException) {
            assertTrue(expected.message.orEmpty().contains("line breaks"))
        }
    }

    @Test
    fun `profile without authentication remains unchanged`() {
        val config = "client\nremote vpn.example.test\nremote-cert-tls server"
        val built = OpenVpnConfigBuilder.build(
            mapOf("openvpn" to mapOf("configText" to config)),
            emptyMap<String, String>(),
        )
        assertEquals("$config\n", built)
    }
}
