package com.esmairo.vpnclient

import java.math.BigInteger
import java.net.InetAddress

/** Pure IPv4/IPv6 route algebra for WireGuard AllowedIPs. */
object WireGuardIpPolicy {
    private const val MAX_PREFIXES = 512

    private data class Prefix(
        val bits: Int,
        val network: BigInteger,
        val length: Int,
    )

    fun validateTargets(targets: List<String>): Boolean = runCatching {
        targets.flatMap(::parseTarget).also(::bounded)
    }.isSuccess

    fun targetsOverlap(first: String, second: String): Boolean = runCatching {
        val left = parseTarget(first)
        val right = parseTarget(second)
        left.any { outer ->
            right.any { inner -> contains(outer, inner) || contains(inner, outer) }
        }
    }.getOrDefault(false)

    fun targetFamilyBits(target: String): Int {
        val bits = parseTarget(target).map { it.bits }.distinct()
        require(bits.size == 1) { "An IP target cannot mix address families." }
        return bits.single()
    }

    fun coversDefaultRoute(value: String, familyBits: Int): Boolean =
        value.split(',')
            .map(String::trim)
            .filter(String::isNotEmpty)
            .flatMap(::parseTarget)
            .any { it.bits == familyBits && it.length == 0 }

    fun filterFamilies(value: String, ipv4: Boolean, ipv6: Boolean): String {
        require(ipv4 || ipv6) { "At least one address family must be enabled." }
        val retained = value.split(',').map(String::trim).filter(String::isNotEmpty).filter {
            when (targetFamilyBits(it)) {
                32 -> ipv4
                128 -> ipv6
                else -> false
            }
        }
        require(retained.isNotEmpty()) {
            "The selected address families exclude every configured network."
        }
        return retained.joinToString(", ")
    }

    /**
     * Produces the peer AllowedIPs used by GoBackend.
     *
     * Split mode intersects VPN inclusions with the profile's cryptokey routes.
     * Full/bypass mode subtracts direct exceptions from those routes. Inputs may
     * be hosts, CIDRs, or inclusive same-family ranges.
     */
    fun effectiveAllowedIps(
        baseAllowedIps: String,
        targets: List<String>,
        mode: String,
    ): String {
        val base = canonical(
            baseAllowedIps.split(',').flatMap { parseTarget(it.trim()) },
        )
        require(base.isNotEmpty()) { "WireGuard AllowedIPs cannot be empty." }
        val policy = canonical(targets.flatMap(::parseTarget))
        require(policy.isNotEmpty()) { "IP routing policy cannot be empty." }
        val result = when (mode) {
            "split" -> intersect(base, policy)
            "full", "bypass" -> subtract(base, policy)
            else -> throw IllegalArgumentException("Unsupported WireGuard routing mode.")
        }
        val bounded = canonical(result).also(::bounded)
        require(bounded.isNotEmpty()) {
            "The IP routing policy excludes every WireGuard peer route."
        }
        return bounded.joinToString(", ", transform = ::format)
    }

    private fun parseTarget(raw: String): List<Prefix> {
        val value = raw.trim()
        require(value.isNotEmpty()) { "IP target is empty." }
        if ('-' in value) {
            val pieces = value.split('-', limit = 2)
            require(pieces.size == 2) { "IP range is malformed." }
            val first = parseAddress(pieces[0].trim())
            val last = parseAddress(pieces[1].trim())
            require(first.bits == last.bits && first.network <= last.network) {
                "IP range endpoints are incompatible."
            }
            return rangeToPrefixes(first.bits, first.network, last.network)
        }
        val pieces = value.split('/', limit = 2)
        val address = parseAddress(pieces[0].trim())
        val length = if (pieces.size == 1) {
            address.bits
        } else {
            pieces[1].toIntOrNull()
                ?: throw IllegalArgumentException("CIDR prefix is malformed.")
        }
        require(length in 0..address.bits) { "CIDR prefix is out of range." }
        return listOf(normalize(Prefix(address.bits, address.network, length)))
    }

    private fun parseAddress(value: String): Prefix {
        if (':' !in value) {
            val pieces = value.split('.')
            require(pieces.size == 4) { "IPv4 address is malformed." }
            var number = BigInteger.ZERO
            for (piece in pieces) {
                require(piece.isNotEmpty() && piece.all(Char::isDigit)) {
                    "IPv4 address is malformed."
                }
                val octet = piece.toIntOrNull()
                require(octet != null && octet in 0..255 &&
                    (piece == "0" || !piece.startsWith('0'))
                ) { "IPv4 address is malformed." }
                number = number.shiftLeft(8).or(BigInteger.valueOf(octet.toLong()))
            }
            return Prefix(32, number, 32)
        }
        require('%' !in value &&
            value.all { it.isDigit() || it.lowercaseChar() in 'a'..'f' || it == ':' || it == '.' }
        ) { "IPv6 address is malformed." }
        val bytes = runCatching { InetAddress.getByName(value).address }
            .getOrElse { throw IllegalArgumentException("IPv6 address is malformed.") }
        require(bytes.size == 16) { "IPv6 address is malformed." }
        return Prefix(128, BigInteger(1, bytes), 128)
    }

    private fun rangeToPrefixes(
        bits: Int,
        first: BigInteger,
        last: BigInteger,
    ): List<Prefix> {
        val prefixes = mutableListOf<Prefix>()
        var cursor = first
        while (cursor <= last) {
            val alignmentBits = if (cursor == BigInteger.ZERO) bits else cursor.lowestSetBit
            val remaining = last.subtract(cursor).add(BigInteger.ONE)
            val rangeBits = remaining.bitLength() - 1
            val blockBits = minOf(alignmentBits, rangeBits, bits)
            prefixes += Prefix(bits, cursor, bits - blockBits)
            require(prefixes.size <= MAX_PREFIXES) { "IP range expands to too many prefixes." }
            cursor = cursor.add(BigInteger.ONE.shiftLeft(blockBits))
        }
        return prefixes
    }

    private fun intersect(base: List<Prefix>, includes: List<Prefix>): List<Prefix> {
        val result = mutableListOf<Prefix>()
        for (left in base) {
            for (right in includes) {
                if (left.bits != right.bits) continue
                when {
                    contains(left, right) -> result += right
                    contains(right, left) -> result += left
                }
            }
        }
        return result
    }

    private fun subtract(base: List<Prefix>, exclusions: List<Prefix>): List<Prefix> {
        var result = base
        for (exclusion in exclusions) {
            result = result.flatMap { subtractOne(it, exclusion) }
            bounded(result)
        }
        return result
    }

    private fun subtractOne(base: Prefix, exclusion: Prefix): List<Prefix> {
        if (base.bits != exclusion.bits || !contains(base, exclusion)) {
            return if (contains(exclusion, base)) emptyList() else listOf(base)
        }
        if (base.length == exclusion.length) return emptyList()
        val childLength = base.length + 1
        val childBlock = BigInteger.ONE.shiftLeft(base.bits - childLength)
        val left = Prefix(base.bits, base.network, childLength)
        val right = Prefix(base.bits, base.network.add(childBlock), childLength)
        return subtractOne(left, exclusion) + subtractOne(right, exclusion)
    }

    private fun canonical(prefixes: List<Prefix>): List<Prefix> {
        val sorted = prefixes.map(::normalize).distinct().sortedWith(
            compareBy<Prefix> { it.bits }.thenBy { it.length }.thenBy { it.network },
        )
        val result = mutableListOf<Prefix>()
        for (prefix in sorted) {
            if (result.none { contains(it, prefix) }) result += prefix
        }
        return result.sortedWith(
            compareBy<Prefix> { it.bits }.thenBy { it.network }.thenBy { it.length },
        )
    }

    private fun normalize(prefix: Prefix): Prefix {
        if (prefix.length == 0) return prefix.copy(network = BigInteger.ZERO)
        val hostBits = prefix.bits - prefix.length
        return prefix.copy(network = prefix.network.shiftRight(hostBits).shiftLeft(hostBits))
    }

    private fun contains(outer: Prefix, inner: Prefix): Boolean {
        if (outer.bits != inner.bits || outer.length > inner.length) return false
        val hostBits = outer.bits - outer.length
        return inner.network.shiftRight(hostBits) == outer.network.shiftRight(hostBits)
    }

    private fun bounded(prefixes: List<Prefix>) {
        require(prefixes.size <= MAX_PREFIXES) {
            "IP routing policy expands beyond $MAX_PREFIXES prefixes."
        }
    }

    private fun format(prefix: Prefix): String {
        val byteCount = prefix.bits / 8
        val raw = prefix.network.toByteArray()
        val bytes = ByteArray(byteCount)
        val sourceOffset = maxOf(0, raw.size - byteCount)
        val copyLength = minOf(raw.size, byteCount)
        System.arraycopy(raw, sourceOffset, bytes, byteCount - copyLength, copyLength)
        return "${InetAddress.getByAddress(bytes).hostAddress}/${prefix.length}"
    }
}
