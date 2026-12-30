package com.esmairo.vpnclient

import org.json.JSONArray
import org.json.JSONObject
import java.net.InetAddress

data class NativeRule(
    val type: String,
    val target: String,
    val route: String,
    val priority: Int,
    val enabled: Boolean,
)

data class NativeRequest(
    val profile: JSONObject,
    val secrets: JSONObject,
    val rules: List<NativeRule>,
    val mode: String,
    val settings: JSONObject,
) {
    val vpnType: String get() = profile.optString("vpnType", "wireguard")
    val serverName: String get() = profile.optString("name", profile.optString("server", "VPN"))
    val wireGuard: JSONObject? get() = profile.optJSONObject("wireguard")

    companion object {
        fun parse(json: String): NativeRequest {
            val root = JSONObject(json)
            val profile = root.optJSONObject("profile")
                ?: throw IllegalArgumentException("Missing VPN profile")
            if (profile.optString("vpnType", "wireguard") != "wireguard") {
                throw UnsupportedOperationException("Only the WireGuard engine is currently operational")
            }
            val rules = mutableListOf<NativeRule>()
            val array = root.optJSONArray("rules") ?: JSONArray()
            for (i in 0 until array.length()) {
                val item = array.optJSONObject(i) ?: continue
                rules += NativeRule(
                    type = item.optString("type"),
                    target = item.optString("target"),
                    route = item.optString("route"),
                    priority = item.optInt("priority", 100),
                    enabled = item.optBoolean("enabled", true),
                )
            }
            return NativeRequest(
                profile = profile,
                secrets = root.optJSONObject("secrets") ?: JSONObject(),
                rules = rules,
                mode = root.optString("mode", "full"),
                settings = root.optJSONObject("settings") ?: JSONObject(),
            )
        }
    }
}

data class PlannedConnection(
    val routes: List<IpNetwork>,
    val allowedApps: Set<String>,
    val disallowedApps: Set<String>,
)

/**
 * Compiles the shared Dart rules into the small set of operations that a
 * VpnService can enforce without a userspace forwarder. Unsupported combinations
 * fail closed instead of being reported as a successful partial connection.
 */
object RoutePlanner {
    fun plan(
        mode: String,
        baseRoutes: List<IpNetwork>,
        rules: List<NativeRule>,
        dnsServers: List<InetAddress>,
        dnsLeakProtection: Boolean,
        ipv4: Boolean,
        ipv6: Boolean,
    ): PlannedConnection {
        require(mode in setOf("full", "split", "bypass")) { "Unknown tunnel mode: $mode" }
        val enabled = rules.filter { it.enabled }.sortedByDescending { it.priority }
        val appRules = enabled.filter { it.type == "app" }
        val networkRules = enabled.filter { it.type == "domain" || it.type == "ip" || it.type == "cidr" || it.type == "ipRange" }
        require(appRules.size + networkRules.size == enabled.size) { "Unknown rule type" }
        require(networkRules.none { it.type == "domain" }) {
            "Domain/subdomain rules require a DNS-aware forwarding engine; this VpnService backend does not support them"
        }
        val familyRoutes = baseRoutes.filter { (ipv4 && it.isIpv4) || (ipv6 && !it.isIpv4) }
        require(familyRoutes.isNotEmpty()) { "No routes for the enabled IP families" }

        val plan = when (mode) {
            "full" -> {
                require(hasDefaultRoute(familyRoutes, ipv4, ipv6)) {
                    "Full tunnel requires default routes in WireGuard AllowedIPs"
                }
                require(networkRules.none { it.route == "direct" }) {
                    "Direct IP/domain exceptions in full mode require a forwarding engine"
                }
                // VPN network rules are valid only when Already covered by the
                // peer AllowedIPs; never add a route the engine would drop.
                for (rule in networkRules) {
                    for (network in IpRules.resolveTarget(rule.target)) {
                        require(familyRoutes.any { it.contains(network) }) {
                            "Network rule ${rule.target} is outside WireGuard AllowedIPs"
                        }
                    }
                }
                val apps = effectiveApps(appRules)
                PlannedConnection(familyRoutes, emptySet(), apps.filterValues { it == "direct" }.keys)
            }
            "split" -> {
                require(appRules.isNotEmpty() || networkRules.isNotEmpty()) {
                    "Split mode has no enabled rules"
                }
                require(appRules.isEmpty() || networkRules.isEmpty()) {
                    "Mixed app and IP/domain split rules require a forwarding engine"
                }
                if (appRules.isNotEmpty()) {
                    val apps = effectiveApps(appRules)
                    val allowed = apps.filterValues { it == "vpn" }.keys
                    require(allowed.isNotEmpty()) { "No applications selected for the VPN" }
                    PlannedConnection(familyRoutes, allowed, emptySet())
                } else {
                    require(networkRules.all { it.route == "vpn" }) {
                        "Direct IP/domain exceptions in split mode require a forwarding engine"
                    }
                    val routes = networkRules.flatMap { IpRules.resolveTarget(it.target) }
                        .filter { (ipv4 && it.isIpv4) || (ipv6 && !it.isIpv4) }
                        .distinct()
                    require(routes.isNotEmpty()) { "No usable IP/domain routes" }
                    for (route in routes) {
                        require(familyRoutes.any { it.contains(route) }) {
                            "Network rule ${route} is outside WireGuard AllowedIPs"
                        }
                    }
                    PlannedConnection(routes, emptySet(), emptySet())
                }
            }
            else -> { // bypass
                require(hasDefaultRoute(familyRoutes, ipv4, ipv6)) {
                    "Bypass mode requires default routes in WireGuard AllowedIPs"
                }
                require(networkRules.isEmpty()) {
                    "IP/domain exceptions in bypass mode require a forwarding engine"
                }
                val apps = effectiveApps(appRules)
                PlannedConnection(familyRoutes, emptySet(), apps.filterValues { it == "direct" }.keys)
            }
        }

        if (dnsLeakProtection) {
            require(dnsServers.isNotEmpty()) { "DNS leak protection requires DNS servers" }
            for (dns in dnsServers) {
                val network = IpNetwork(dns, if (dns.address.size == 4) 32 else 128)
                require(plan.routes.any { it.contains(network) }) {
                    "DNS server $dns is outside the tunnel routes; refusing a DNS leak"
                }
            }
        }
        return plan
    }

    private fun hasDefaultRoute(routes: List<IpNetwork>, ipv4: Boolean, ipv6: Boolean): Boolean {
        val has4 = !ipv4 || routes.any { it.isIpv4 && it.prefixLength == 0 }
        val has6 = !ipv6 || routes.any { !it.isIpv4 && it.prefixLength == 0 }
        return has4 && has6
    }

    private fun effectiveApps(rules: List<NativeRule>): Map<String, String> {
        val result = linkedMapOf<String, String>()
        // Rules are already priority sorted. The first rule for an exact app
        // target wins, matching the Dart engine's conflict behavior.
        for (rule in rules) {
            require(rule.target.isNotBlank()) { "Empty application rule" }
            if (!result.containsKey(rule.target)) result[rule.target] = rule.route
        }
        // An explicit route is required for every entry; unknown values must not
        // silently become a direct or VPN decision.
        require(result.values.all { it in setOf("vpn", "direct") }) { "Unknown app route" }
        return result
    }
}
