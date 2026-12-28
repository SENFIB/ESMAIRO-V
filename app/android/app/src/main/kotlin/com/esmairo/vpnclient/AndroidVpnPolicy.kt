package com.esmairo.vpnclient

/** Pure policy gate kept separate from Android framework APIs for JVM tests. */
data class NativePolicyFailure(
    val code: String,
    val component: String,
    val message: String,
)

object PlatformIkev2StatePolicy {
    // VpnProfileState constants, kept in this framework-free policy so JVM
    // tests can verify process-restoration decisions on every build.
    const val DISCONNECTED = 0
    const val CONNECTING = 1
    const val CONNECTED = 2
    const val FAILED = 3
    const val MIN_PROFILE_STATE_API = 33

    fun shouldRestoreOwnership(apiLevel: Int, platformState: Int?): Boolean =
        apiLevel < MIN_PROFILE_STATE_API || platformState == CONNECTING || platformState == CONNECTED

    fun canConfirmNetwork(apiLevel: Int, platformState: Int?): Boolean =
        apiLevel < MIN_PROFILE_STATE_API || platformState == CONNECTED

    fun isTerminalFailure(apiLevel: Int, platformState: Int?): Boolean =
        apiLevel >= MIN_PROFILE_STATE_API && platformState == FAILED
}

object AndroidVpnPolicy {
    const val MIN_WIREGUARD_API = 26
    const val MIN_PLATFORM_IKEV2_API = 30

    fun protocols(apiLevel: Int, openVpnAvailable: Boolean = false): List<String> = buildList {
        if (apiLevel >= MIN_WIREGUARD_API) add("wireguard")
        if (apiLevel >= MIN_PLATFORM_IKEV2_API) add("ikev2")
        if (apiLevel >= MIN_WIREGUARD_API && openVpnAvailable) add("openvpn")
    }

    fun validateConnect(
        apiLevel: Int,
        protocol: String?,
        mode: String,
        settings: Map<*, *>,
        rules: List<*>,
        platformLockdown: Boolean = false,
        openVpnAvailable: Boolean = false,
    ): NativePolicyFailure? {
        val ipv4 = settings["ipv4"] as? Boolean ?: true
        val ipv6 = settings["ipv6"] as? Boolean ?: true
        if (!ipv4 && !ipv6) {
            return NativePolicyFailure(
                "INVALID_PROFILE",
                "android_address_family",
                "At least one address family must be enabled.",
            )
        }
        val protectionRequested =
            (settings["killSwitchMode"] as? String ?: "disabled") != "disabled" ||
                (settings["dnsLeakProtection"] as? Boolean) == true
        if (protectionRequested && !platformLockdown) {
            return NativePolicyFailure(
                "CAPABILITY_UNAVAILABLE",
                "android_vpn_lockdown",
                "Enable ESMAIRO V as Android Always-on VPN with 'Block connections without VPN' before requesting kill-switch or DNS leak protection.",
            )
        }
        if (protectionRequested &&
            (mode != "full" || effectiveRules(rules, mode).isNotEmpty())
        ) {
            return NativePolicyFailure(
                "CAPABILITY_UNAVAILABLE",
                "android_vpn_lockdown",
                "Android lockdown protection is supported only for a full tunnel without direct routing exceptions.",
            )
        }
        return when (protocol) {
            "ikev2" -> validateIkev2(apiLevel, mode, settings, rules)
            "wireguard" -> validateWireGuard(apiLevel, mode, settings, rules)
            "openvpn" -> validateOpenVpn(
                apiLevel,
                mode,
                settings,
                rules,
                openVpnAvailable,
                platformLockdown,
            )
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
        if ((settings["ipv4"] as? Boolean ?: true) != true ||
            (settings["ipv6"] as? Boolean ?: true) != true
        ) {
            return NativePolicyFailure(
                "CAPABILITY_UNAVAILABLE",
                "android_vpn_manager",
                "Platform IKEv2 does not expose per-family routing controls.",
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
        val enabled = rules.mapNotNull { it as? Map<*, *> }.filter {
            it["enabled"] as? Boolean ?: true
        }
        for (leftIndex in enabled.indices) {
            for (rightIndex in leftIndex + 1 until enabled.size) {
                val left = enabled[leftIndex]
                val right = enabled[rightIndex]
                if (left["type"] != right["type"] || left["route"] == right["route"]) continue
                val overlaps = when (left["type"]) {
                    "app" -> left["target"] == right["target"]
                    "ipRange" -> WireGuardIpPolicy.targetsOverlap(
                        (left["target"] as? String).orEmpty(),
                        (right["target"] as? String).orEmpty(),
                    )
                    else -> false
                }
                if (overlaps) {
                    return NativePolicyFailure(
                        "CAPABILITY_UNAVAILABLE",
                        "android_wireguard",
                        "Overlapping opposite-choice rules cannot preserve first-match priority in Android VPN routes.",
                    )
                }
            }
        }
        val effective = effectiveRules(rules, mode)
        if (mode != "full" && effective.isEmpty()) {
            return NativePolicyFailure(
                "UNSUPPORTED_ROUTING_MODE",
                "android_wireguard",
                "The selected split-tunnel mode has no enabled routing rules.",
            )
        }
        if (effective.any { it["type"] !in setOf("app", "ipRange") }) {
            return NativePolicyFailure(
                "CAPABILITY_UNAVAILABLE",
                "android_wireguard",
                "The WireGuard backend enforces application and IP/CIDR/range rules, not domain rules.",
            )
        }
        val appRules = effective.filter { it["type"] == "app" }
        val ipRules = effective.filter { it["type"] == "ipRange" }
        if (appRules.any { !validPackageName(it["target"] as? String) }) {
            return NativePolicyFailure(
                "INVALID_PROFILE",
                "android_wireguard",
                "Application routing rules must contain a valid Android package name.",
            )
        }
        if (!WireGuardIpPolicy.validateTargets(
                ipRules.map { (it["target"] as? String).orEmpty() },
            )
        ) {
            return NativePolicyFailure(
                "INVALID_PROFILE",
                "android_wireguard",
                "IP routing rules must contain valid IPv4/IPv6 hosts, CIDRs, or ranges.",
            )
        }
        if (mode == "split" && appRules.isNotEmpty() && ipRules.isNotEmpty()) {
            return NativePolicyFailure(
                "CAPABILITY_UNAVAILABLE",
                "android_wireguard",
                "Split-mode application and IP inclusions cannot be combined without changing OR policy semantics.",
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
            val ipv4 = settings["ipv4"] as? Boolean ?: true
            val ipv6 = settings["ipv6"] as? Boolean ?: true
            val validServers = servers.filterIsInstance<String>().filter { server ->
                '/' !in server && '-' !in server && runCatching {
                    when (WireGuardIpPolicy.targetFamilyBits(server)) {
                        32 -> ipv4
                        128 -> ipv6
                        else -> false
                    }
                }.getOrDefault(false)
            }
            if (validServers.size != servers.size || validServers.isEmpty()) {
                return NativePolicyFailure(
                    "INVALID_PROFILE",
                    "android_wireguard",
                    "Custom DNS servers must be valid addresses in an enabled family.",
                )
            }
        }
        return null
    }

    private fun validateOpenVpn(
        apiLevel: Int,
        mode: String,
        settings: Map<*, *>,
        rules: List<*>,
        available: Boolean,
        platformLockdown: Boolean,
    ): NativePolicyFailure? {
        if (apiLevel < MIN_WIREGUARD_API || !available) {
            return NativePolicyFailure(
                "DEPENDENCY_MISSING",
                "android_openvpn_dependency",
                "OpenVPN for Android (de.blinkt.openvpn) and its external API are required.",
            )
        }
        if (platformLockdown) {
            return NativePolicyFailure(
                "CAPABILITY_UNAVAILABLE",
                "android_openvpn_external",
                "ESMAIRO V owns Android Always-on VPN lockdown. Disable it before using the separately installed OpenVPN engine.",
            )
        }
        if (mode != "full" || effectiveRules(rules, mode).isNotEmpty()) {
            return NativePolicyFailure(
                "UNSUPPORTED_ROUTING_MODE",
                "android_openvpn_external",
                "The external OpenVPN adapter supports profile-defined full-tunnel routing only.",
            )
        }
        val protectionRequested =
            (settings["killSwitchMode"] as? String ?: "disabled") != "disabled" ||
                (settings["dnsLeakProtection"] as? Boolean) == true
        if (protectionRequested) {
            return NativePolicyFailure(
                "CAPABILITY_UNAVAILABLE",
                "android_openvpn_external",
                "ESMAIRO V cannot enforce kill-switch or DNS policy inside the separately installed OpenVPN app.",
            )
        }
        if ((settings["dnsMode"] as? String ?: "automatic") != "automatic") {
            return NativePolicyFailure(
                "CAPABILITY_UNAVAILABLE",
                "android_openvpn_external",
                "The external OpenVPN engine owns DNS configuration; ESMAIRO V custom DNS is unavailable.",
            )
        }
        if ((settings["ipv4"] as? Boolean ?: true) != true ||
            (settings["ipv6"] as? Boolean ?: true) != true
        ) {
            return NativePolicyFailure(
                "CAPABILITY_UNAVAILABLE",
                "android_openvpn_external",
                "Address families for external OpenVPN must be controlled by the validated .ovpn profile.",
            )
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
