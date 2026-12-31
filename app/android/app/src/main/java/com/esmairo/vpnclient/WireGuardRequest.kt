package com.esmairo.vpnclient

import org.json.JSONArray
import org.json.JSONObject
import java.math.BigInteger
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
    // Presentation-only metadata used by the foreground notification.
    val language: String = "en",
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
                language = root.optString("language", "en"),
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
 * Compiles the shared Dart rules into operations that Android VpnService can
 * enforce without a userspace forwarder.
 *
 * VpnService can enforce app inclusion/exclusion and destination routes. It
 * cannot enforce DNS names or the cross-dimensional priority of an app rule and
 * an IP rule. Those combinations are rejected explicitly. Numeric IP rules are
 * compiled as an interval decision table: higher priority rules overwrite lower
 * priority ones, and equal-priority rules retain declaration order. This lets a
 * full/bypass tunnel express direct exceptions without inventing a default route
 * that would accidentally capture them again.
 */
object RoutePlanner {
    private data class IndexedRule(val rule: NativeRule, val order: Int)
    private data class Span(val first: BigInteger, val last: BigInteger, val bits: Int)
    private data class Decision(val first: BigInteger, val last: BigInteger, val bits: Int, val vpn: Boolean)
    private data class ParsedRule(
        val target: String,
        val route: String,
        val priority: Int,
        val order: Int,
        val spans: List<Span>,
    )

    fun plan(
        mode: String,
        baseRoutes: List<IpNetwork>,
        rules: List<NativeRule>,
        dnsServers: List<InetAddress>,
        dnsLeakProtection: Boolean,
        ipv4: Boolean,
        ipv6: Boolean,
        killSwitch: Boolean = false,
        singlePeer: Boolean = true,
    ): PlannedConnection {
        require(mode in setOf("full", "split", "bypass")) { "Unknown tunnel mode: $mode" }
        require(ipv4 || ipv6) { "At least one IP family must be enabled" }

        // mapIndexedNotNull retains the original position for deterministic
        // equal-priority behavior even on JVMs with unstable sorting.
        val enabled = rules.mapIndexedNotNull { index, rule ->
            if (rule.enabled) IndexedRule(rule, index) else null
        }.sortedWith(compareByDescending<IndexedRule> { it.rule.priority }.thenBy { it.order })
        val appRules = enabled.map { it.rule }.filter { it.type == "app" }
        val networkRules = enabled.filter {
            it.rule.type == "domain" || it.rule.type == "ip" ||
                it.rule.type == "cidr" || it.rule.type == "ipRange"
        }
        require(appRules.size + networkRules.size == enabled.size) { "Unknown rule type" }
        require(networkRules.none { it.rule.type == "domain" }) {
            "Domain/subdomain rules require a DNS-aware forwarding engine; this VpnService backend does not support them"
        }
        require(appRules.isEmpty() || networkRules.isEmpty()) {
            "Mixed app and IP/domain rules require a forwarding engine with cross-dimensional priority"
        }

        if (killSwitch) {
            require(mode == "full") { "Kill Switch is only supported for a full tunnel on Android" }
            require(singlePeer) { "Kill Switch requires exactly one WireGuard peer" }
            require(enabled.none { it.rule.type == "app" || it.rule.route == "direct" }) {
                "Kill Switch cannot be combined with app or direct-route exceptions on Android"
            }
        }
        if (dnsLeakProtection) {
            require(killSwitch) { "DNS leak protection requires the full-tunnel Kill Switch on Android" }
        }

        val familyRoutes = baseRoutes
            .map { it.masked() }
            .filter { (ipv4 && it.isIpv4) || (ipv6 && !it.isIpv4) }
        require(familyRoutes.isNotEmpty()) { "No routes for the enabled IP families" }
        val enabledBits = mutableSetOf<Int>()
        if (ipv4) enabledBits += 32
        if (ipv6) enabledBits += 128

        val plan = when (mode) {
            "full", "bypass" -> {
                require(hasDefaultRoute(familyRoutes, ipv4, ipv6)) {
                    "$mode tunnel requires default routes in WireGuard AllowedIPs"
                }
                val routes = if (networkRules.isEmpty()) {
                    familyRoutes
                } else {
                    compileRoutes(familyRoutes, networkRules, defaultVpn = true, enabledBits = enabledBits)
                }
                require(routes.isNotEmpty()) { "The rules leave no usable VPN routes" }
                val apps = effectiveApps(appRules)
                PlannedConnection(
                    routes = routes,
                    allowedApps = emptySet(),
                    disallowedApps = apps.filterValues { it == "direct" }.keys,
                )
            }
            else -> { // split: unmatched destinations and apps go direct
                require(appRules.isNotEmpty() || networkRules.isNotEmpty()) {
                    "Split mode has no enabled rules"
                }
                if (appRules.isNotEmpty()) {
                    val apps = effectiveApps(appRules)
                    val allowed = apps.filterValues { it == "vpn" }.keys
                    require(allowed.isNotEmpty()) { "No applications selected for the VPN" }
                    // With no network rules, all AllowedIPs must be available to
                    // the selected apps; other apps remain outside the VPN.
                    PlannedConnection(familyRoutes, allowed, apps.filterValues { it == "direct" }.keys)
                } else {
                    val routes = compileRoutes(familyRoutes, networkRules, defaultVpn = false, enabledBits = enabledBits)
                    require(routes.isNotEmpty()) { "No usable split routes" }
                    PlannedConnection(routes, emptySet(), emptySet())
                }
            }
        }

        if (dnsLeakProtection) {
            require(dnsServers.isNotEmpty()) { "DNS leak protection requires DNS servers" }
            for (dns in dnsServers) {
                val network = IpNetwork(dns, if (dns.address.size == 4) 32 else 128).masked()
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
        // rules are already priority sorted. The first rule for an exact app
        // target wins, matching the Dart engine's conflict behavior.
        for (rule in rules) {
            val target = rule.target.trim()
            require(target.isNotEmpty()) { "Empty application rule" }
            require(target.none { it.isWhitespace() }) { "Invalid application identifier: $target" }
            if (!result.containsKey(target)) result[target] = rule.route
        }
        require(result.values.all { it in setOf("vpn", "direct") }) { "Unknown app route" }
        return result
    }

    private fun compileRoutes(
        baseRoutes: List<IpNetwork>,
        rules: List<IndexedRule>,
        defaultVpn: Boolean,
        enabledBits: Set<Int>,
    ): List<IpNetwork> {
        val parsed = rules.map { indexed ->
            val rule = indexed.rule
            require(rule.route == "vpn" || rule.route == "direct") {
                "Unknown network route: ${rule.route}"
            }
            val networks = try {
                IpRules.resolveTarget(rule.target)
            } catch (error: IllegalArgumentException) {
                throw IllegalArgumentException("Invalid network rule ${rule.target}: ${error.message}", error)
            }
            ParsedRule(
                target = rule.target,
                route = rule.route,
                priority = rule.priority,
                order = indexed.order,
                spans = networks.map { spanFromNetwork(it) },
            )
        }

        val result = mutableListOf<IpNetwork>()
        for (bits in listOf(32, 128)) {
            val familyBase = baseRoutes.filter { it.bits == bits }
            if (familyBase.isEmpty()) continue
            result += compileFamily(familyBase, parsed, defaultVpn, bits, enabledBits)
        }
        return result.distinct()
    }

    private fun compileFamily(
        baseRoutes: List<IpNetwork>,
        rules: List<ParsedRule>,
        defaultVpn: Boolean,
        bits: Int,
        enabledBits: Set<Int>,
    ): List<IpNetwork> {
        val baseSpans = normalizeSpans(baseRoutes.map { spanFromNetwork(it) })
        val baseDecisions = baseSpans.map { Decision(it.first, it.last, bits, defaultVpn) }
        val applicable = rules.mapNotNull { rule ->
            val spans = intersect(rule.spans, baseSpans).filter { it.bits == bits }
            if (spans.isEmpty() && rule.route == "vpn" && rule.spans.any { it.bits in enabledBits }) {
                throw IllegalArgumentException("VPN rule ${rule.target} is outside WireGuard AllowedIPs")
            }
            if (spans.isEmpty()) null else rule.copy(spans = spans)
        }.sortedWith(compareBy<ParsedRule> { it.priority }.thenByDescending { it.order })

        var decisions = baseDecisions
        for (rule in applicable) {
            // Lower priorities are applied first. For equal priorities, later
            // declarations are applied first so the earlier declaration wins,
            // exactly as in SplitTunnelEngine's stable descending sort.
            val remaining = decisions.flatMap { subtract(it, rule.spans) }
            val additions = rule.spans.map { Decision(it.first, it.last, bits, rule.route == "vpn") }
            decisions = normalizeDecisions(remaining + additions)
        }
        return decisions.filter { it.vpn }.flatMap { decision ->
            IpRules.rangeToNetworks(decision.first, decision.last, bits)
        }
    }

    private fun spanFromNetwork(network: IpNetwork): Span {
        val masked = network.masked()
        val first = IpRules.toBigInteger(masked.address)
        val size = BigInteger.ONE.shiftLeft(masked.bits - masked.prefixLength)
        return Span(first, first.add(size).subtract(BigInteger.ONE), masked.bits)
    }

    private fun intersect(left: List<Span>, right: List<Span>): List<Span> {
        val result = mutableListOf<Span>()
        for (a in left) {
            for (b in right) {
                if (a.bits != b.bits) continue
                val first = if (a.first > b.first) a.first else b.first
                val last = if (a.last < b.last) a.last else b.last
                if (first <= last) result += Span(first, last, a.bits)
            }
        }
        return normalizeSpans(result)
    }

    private fun subtract(decision: Decision, cuts: List<Span>): List<Decision> {
        var pieces = listOf(decision)
        for (cut in cuts) {
            if (cut.bits != decision.bits) continue
            val next = mutableListOf<Decision>()
            for (piece in pieces) {
                if (cut.last < piece.first || cut.first > piece.last) {
                    next += piece
                    continue
                }
                if (cut.first > piece.first) {
                    next += Decision(piece.first, cut.first.subtract(BigInteger.ONE), piece.bits, piece.vpn)
                }
                if (cut.last < piece.last) {
                    next += Decision(cut.last.add(BigInteger.ONE), piece.last, piece.bits, piece.vpn)
                }
            }
            pieces = next
        }
        return pieces
    }

    private fun normalizeSpans(values: List<Span>): List<Span> {
        if (values.isEmpty()) return emptyList()
        val sorted = values.sortedWith(compareBy<Span> { it.bits }.thenBy { it.first }.thenBy { it.last })
        val result = mutableListOf<Span>()
        for (value in sorted) {
            val previous = result.lastOrNull()
            if (previous == null || previous.bits != value.bits || value.first > previous.last) {
                result += value
                continue
            }
            require(value.first <= previous.last.add(BigInteger.ONE)) { "Overlapping IP ranges" }
            require(previous.bits == value.bits) { "Cannot merge address families" }
            // Spans do not carry a decision, so overlapping base spans are
            // coalesced. Decision normalization below handles route labels.
            result[result.lastIndex] = Span(
                previous.first,
                if (value.last > previous.last) value.last else previous.last,
                previous.bits,
            )
        }
        return result
    }

    private fun normalizeDecisions(values: List<Decision>): List<Decision> {
        if (values.isEmpty()) return emptyList()
        val sorted = values.sortedWith(compareBy<Decision> { it.first }.thenBy { it.last })
        val result = mutableListOf<Decision>()
        for (value in sorted) {
            val previous = result.lastOrNull()
            if (previous == null || previous.bits != value.bits || value.first > previous.last) {
                result += value
                continue
            }
            require(value.first <= previous.last.add(BigInteger.ONE)) { "Overlapping IP decisions" }
            require(previous.bits == value.bits && previous.vpn == value.vpn) {
                "Conflicting IP decisions after rule compilation"
            }
            result[result.lastIndex] = Decision(
                previous.first,
                if (value.last > previous.last) value.last else previous.last,
                previous.bits,
                previous.vpn,
            )
        }
        return result
    }
}
