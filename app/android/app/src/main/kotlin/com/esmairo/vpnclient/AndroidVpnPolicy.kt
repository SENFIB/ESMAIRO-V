package com.esmairo.vpnclient

/** Pure policy gate kept separate from Android framework APIs for JVM tests. */
data class NativePolicyFailure(
    val code: String,
    val component: String,
    val message: String,
)

object AndroidVpnPolicy {
    const val MIN_PLATFORM_IKEV2_API = 30

    fun protocols(apiLevel: Int): List<String> =
        if (apiLevel >= MIN_PLATFORM_IKEV2_API) listOf("ikev2") else emptyList()

    fun validateConnect(
        apiLevel: Int,
        protocol: String?,
        mode: String,
        settings: Map<*, *>,
        rules: List<*>,
    ): NativePolicyFailure? {
        if (apiLevel < MIN_PLATFORM_IKEV2_API) {
            return NativePolicyFailure(
                "ENGINE_NOT_AVAILABLE",
                "android_vpn_manager",
                "Android platform IKEv2 requires Android 11 (API 30) or newer.",
            )
        }
        if (protocol != "ikev2") {
            return NativePolicyFailure(
                "ENGINE_NOT_AVAILABLE",
                "android_protocol_registry",
                "$protocol has no integrated Android transport.",
            )
        }
        if (mode != "full") {
            return NativePolicyFailure(
                "UNSUPPORTED_ROUTING_MODE",
                "android_vpn_manager",
                "Platform IKEv2 supports full tunnel only; policy routing requires a VpnService transport.",
            )
        }
        val hasDirectException = rules.any { rawRule ->
            val rule = rawRule as? Map<*, *> ?: return@any false
            (rule["enabled"] as? Boolean ?: true) && rule["route"] == "direct"
        }
        if (hasDirectException) {
            return NativePolicyFailure(
                "CAPABILITY_UNAVAILABLE",
                "android_vpn_manager",
                "Platform IKEv2 cannot enforce direct app, domain, or IP exceptions.",
            )
        }
        if ((settings["killSwitchMode"] as? String ?: "disabled") != "disabled") {
            return NativePolicyFailure(
                "CAPABILITY_UNAVAILABLE",
                "android_vpn_manager",
                "This app cannot enforce Android Always-on VPN lockdown for a platform IKEv2 profile.",
            )
        }
        if ((settings["dnsLeakProtection"] as? Boolean) == true) {
            return NativePolicyFailure(
                "CAPABILITY_UNAVAILABLE",
                "android_vpn_manager",
                "DNS leak protection cannot be audited through Android PlatformVpnProfile.",
            )
        }
        if ((settings["dnsMode"] as? String ?: "automatic") != "automatic") {
            return NativePolicyFailure(
                "CAPABILITY_UNAVAILABLE",
                "android_vpn_manager",
                "Android platform IKEv2 accepts DNS from the authenticated VPN gateway only.",
            )
        }
        return null
    }
}
