package com.esmairo.vpnclient

/** Pure policy gate kept separate from Android framework APIs for JVM tests. */
data class NativePolicyFailure(
    val code: String,
    val component: String,
    val message: String,
)

object AndroidVpnPolicy {
    const val MIN_WIREGUARD_API = 26
    const val MIN_PLATFORM_IKEV2_API = 30

    fun protocols(apiLevel: Int): List<String> = buildList {
        if (apiLevel >= MIN_WIREGUARD_API) add("wireguard")
        if (apiLevel >= MIN_PLATFORM_IKEV2_API) add("ikev2")
    }

    fun validateConnect(
        apiLevel: Int,
        protocol: String?,
        mode: String,
        settings: Map<*, *>,
        rules: List<*>,
    ): NativePolicyFailure? {
        if ((settings["killSwitchMode"] as? String ?: "disabled") != "disabled") {
            return NativePolicyFailure(
                "CAPABILITY_UNAVAILABLE",
                "android_vpn_lockdown",
                "This app cannot programmatically enforce Android Always-on VPN lockdown.",
            )
        }
        if ((settings["dnsLeakProtection"] as? Boolean) == true) {
            return NativePolicyFailure(
                "CAPABILITY_UNAVAILABLE",
                "android_dns",
                "Audited DNS leak protection is not available on this Android backend.",
            )
        }
        return when (protocol) {
            "ikev2" -> validateIkev2(apiLevel, mode, settings, rules)
            "wireguard" -> validateWireGuard(apiLevel, mode, settings, rules)
            else -> NativePolicyFailure(
                "ENGINE_NOT_AVAILABLE",
                "android_protocol_registry",
                "$protocol has no integrated Android transport.",
            )
        }
    }

    private fun validateIkev2(
        apiLevel: Int,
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
        if (mode != "full") {
            return NativePolicyFailure(
                "UNSUPPORTED_ROUTING_MODE",
                "android_vpn_manager",
                "Platform IKEv2 supports full tunnel only.",
            )
        }
        if (effectiveRules(rules, mode).isNotEmpty()) {
            return NativePolicyFailure(
                "CAPABILITY_UNAVAILABLE",
                "android_vpn_manager",
                "Platform IKEv2 cannot enforce app, domain, or IP exceptions.",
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

    private fun validateWireGuard(
        apiLevel: Int,
        mode: String,
        settings: Map<*, *>,
        rules: List<*>,
    ): NativePolicyFailure? {
        if (apiLevel < MIN_WIREGUARD_API) {
            return NativePolicyFailure(
                "ENGINE_NOT_AVAILABLE",
                "android_wireguard",
                "The WireGuard backend requires Android 8 (API 26) or newer.",
            )
        }
        if (mode !in setOf("full", "split", "bypass")) {
            return NativePolicyFailure(
                "UNSUPPORTED_ROUTING_MODE",
                "android_wireguard",
                "The requested WireGuard routing mode is invalid.",
            )
        }
        val effective = effectiveRules(rules, mode)
        if (mode != "full" && effective.isEmpty()) {
            return NativePolicyFailure(
                "UNSUPPORTED_ROUTING_MODE",
                "android_wireguard",
                "The selected split-tunnel mode has no enabled routing rules.",
            )
        }
        if (effective.any { it["type"] != "app" }) {
            return NativePolicyFailure(
                "CAPABILITY_UNAVAILABLE",
                "android_wireguard",
                "The WireGuard backend currently enforces application rules only.",
            )
        }
        if (effective.any { !validPackageName(it["target"] as? String) }) {
            return NativePolicyFailure(
                "INVALID_PROFILE",
                "android_wireguard",
                "Application routing rules must contain a valid Android package name.",
            )
        }
        if ((settings["dnsMode"] as? String) == "custom") {
            val servers = settings["customDns"] as? List<*>
            if (servers.isNullOrEmpty()) {
                return NativePolicyFailure(
                    "INVALID_PROFILE",
                    "android_wireguard",
                    "Custom DNS mode requires at least one DNS server.",
                )
            }
        }
        return null
    }

    private fun validPackageName(value: String?): Boolean =
        value != null &&
            Regex("^[A-Za-z_][A-Za-z0-9_]*(\\.[A-Za-z_][A-Za-z0-9_]*)+$")
                .matches(value)

    private fun effectiveRules(rules: List<*>, mode: String): List<Map<*, *>> {
        val defaultRoute = if (mode == "split") "direct" else "vpn"
        return rules.mapNotNull { it as? Map<*, *> }.filter { rule ->
            (rule["enabled"] as? Boolean ?: true) && rule["route"] != defaultRoute
        }
    }
}
