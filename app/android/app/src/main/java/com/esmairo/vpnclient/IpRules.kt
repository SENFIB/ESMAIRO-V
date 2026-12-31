package com.esmairo.vpnclient

import java.math.BigInteger
import java.net.Inet6Address
import java.net.InetAddress

/** A numeric IP network used by the native route planner. */
data class IpNetwork(val address: InetAddress, val prefixLength: Int) {
    val bits: Int get() = if (address.address.size == 4) 32 else 128
    val isIpv4: Boolean get() = address.address.size == 4

    init {
        require(prefixLength in 0..bits) { "Invalid prefix length: $prefixLength" }
    }

    fun masked(): IpNetwork = IpNetwork(IpRules.maskAddress(address, prefixLength), prefixLength)

    fun contains(other: IpNetwork): Boolean {
        if (bits != other.bits || prefixLength > other.prefixLength) return false
        val network = masked()
        // Compare both networks at this network's prefix. Masking `other`
        // at its own (more specific) prefix would incorrectly reject a host
        // or subnet that is inside this network.
        val candidate = IpNetwork(other.address, prefixLength).masked()
        return IpRules.toBigInteger(network.address) == IpRules.toBigInteger(candidate.address)
    }

    override fun toString(): String = "${address.hostAddress}/$prefixLength"
}

/**
 * Numeric IP/CIDR/range parsing and exact range-to-CIDR summarization.
 *
 * Numeric parsing is deliberately implemented here instead of calling
 * InetAddress.getByName for untrusted input. The JDK resolver can perform a DNS
 * lookup for some malformed numeric-looking strings; that would violate the
 * kill-switch/DNS-leak guarantees and make tests environment-dependent.
 */
object IpRules {
    private val ipv4Pattern = Regex("^[0-9]+(?:\\.[0-9]+){3}$")
    private val hexPattern = Regex("^[0-9A-Fa-f]{1,4}$")
    private val decimalPattern = Regex("^[0-9]+$")

    fun parseNumeric(address: String): InetAddress? {
        val value = address.trim()
        if (value.isEmpty()) return null
        return when {
            value.contains(':') -> parseIpv6(value)
            value.contains('.') -> parseIpv4(value)
            else -> null
        }
    }

    private fun parseIpv4(value: String): InetAddress? {
        if (!ipv4Pattern.matches(value)) return null
        val bytes = ByteArray(4)
        for ((index, part) in value.split('.').withIndex()) {
            // Do not let the platform interpret leading zeroes as octal or use
            // a hostname resolver as a fallback.
            if (part.length > 3 || !decimalPattern.matches(part)) return null
            val octet = part.toIntOrNull() ?: return null
            if (octet !in 0..255) return null
            bytes[index] = octet.toByte()
        }
        return InetAddress.getByAddress(bytes)
    }

    private fun parseIpv6(value: String): InetAddress? {
        if (value.isEmpty() || value.contains('%')) return null
        var address = value
        if (address.contains('.')) {
            val lastColon = address.lastIndexOf(':')
            if (lastColon < 0) return null
            val ipv4 = parseIpv4(address.substring(lastColon + 1)) ?: return null
            val bytes = ipv4.address
            val high = ((bytes[0].toInt() and 0xff) shl 8) or (bytes[1].toInt() and 0xff)
            val low = ((bytes[2].toInt() and 0xff) shl 8) or (bytes[3].toInt() and 0xff)
            address = address.substring(0, lastColon) + ":" + high.toString(16) + ":" + low.toString(16)
        }
        if (address.any { char ->
                char != ':' && char !in '0'..'9' && char !in 'a'..'f' && char !in 'A'..'F'
            }) return null

        val compression = address.indexOf("::")
        if (compression >= 0 && address.indexOf("::", compression + 2) >= 0) return null
        val hasCompression = compression >= 0
        val sides = if (hasCompression) {
            listOf(address.substring(0, compression), address.substring(compression + 2))
        } else {
            listOf(address)
        }
        val left = parseGroups(sides[0]) ?: return null
        val right = if (hasCompression) parseGroups(sides[1]) ?: return null else emptyList()
        val missing = if (hasCompression) 8 - left.size - right.size else 0
        if (hasCompression && missing < 1) return null
        if (!hasCompression && left.size != 8) return null
        val groups = left + List(missing) { 0 } + right
        if (groups.size != 8) return null

        val bytes = ByteArray(16)
        for ((index, group) in groups.withIndex()) {
            bytes[index * 2] = (group ushr 8).toByte()
            bytes[index * 2 + 1] = group.toByte()
        }
        // InetAddress.getByAddress() collapses IPv4-mapped IPv6 addresses to
        // Inet4Address on some runtimes. Keep the address family explicit so
        // mapped IPv6 rules are not accidentally treated as IPv4 routes.
        return Inet6Address.getByAddress(null, bytes, -1)
    }

    private fun parseGroups(value: String): List<Int>? {
        if (value.isEmpty()) return emptyList()
        val result = mutableListOf<Int>()
        for (part in value.split(':')) {
            if (!hexPattern.matches(part)) return null
            result += part.toInt(16)
        }
        return result
    }

    fun parseNetwork(target: String): IpNetwork? {
        val value = target.trim()
        val slash = value.indexOf('/')
        if (slash >= 0 && slash != value.lastIndexOf('/')) return null
        val addressText = if (slash >= 0) value.substring(0, slash) else value
        val address = parseNumeric(addressText) ?: return null
        val bits = if (address.address.size == 4) 32 else 128
        val prefix = if (slash >= 0) {
            val prefixText = value.substring(slash + 1)
            if (!decimalPattern.matches(prefixText)) return null
            val parsed = prefixText.toIntOrNull() ?: return null
            if (parsed !in 0..bits) return null
            parsed
        } else bits
        return IpNetwork(address, prefix).masked()
    }

    fun parseRange(target: String): List<IpNetwork>? {
        val value = target.trim()
        val dash = value.indexOf('-')
        if (dash <= 0 || dash != value.lastIndexOf('-')) return null
        val start = parseNumeric(value.substring(0, dash)) ?: return null
        val end = parseNumeric(value.substring(dash + 1)) ?: return null
        if (start.address.size != end.address.size) return null
        val first = toBigInteger(start)
        val last = toBigInteger(end)
        if (first > last) return null
        return rangeToNetworks(first, last, if (start.address.size == 4) 32 else 128)
    }

    /** Resolve a domain only through the explicit domain API. Numeric rules never
     * reach this method, so a malformed IP can never become a DNS lookup. */
    fun resolveDomain(domain: String): List<IpNetwork> {
        val value = domain.trim()
        require(value.isNotEmpty()) { "Empty domain" }
        val addresses = InetAddress.getAllByName(value)
        if (addresses.isEmpty()) throw IllegalArgumentException("DNS returned no addresses for $value")
        return addresses.map { address ->
            val bits = if (address.address.size == 4) 32 else 128
            IpNetwork(address, bits).masked()
        }.distinct()
    }

    fun resolveTarget(target: String): List<IpNetwork> {
        val value = target.trim()
        if (value.isEmpty()) throw IllegalArgumentException("Empty rule target")
        parseRange(value)?.let { return it }
        parseNetwork(value)?.let { return listOf(it) }
        throw IllegalArgumentException("Invalid numeric IP/network/range: $value")
    }

    fun toBigInteger(address: InetAddress): BigInteger = BigInteger(1, address.address)

    fun fromBigInteger(value: BigInteger, bits: Int): InetAddress {
        require(bits == 32 || bits == 128) { "Unsupported address size: $bits" }
        require(value.signum() >= 0 && value.bitLength() <= bits) { "Address is outside its family" }
        val size = bits / 8
        val bytes = value.toByteArray()
        val result = ByteArray(size)
        val copyCount = minOf(size, bytes.size)
        bytes.copyInto(result, destinationOffset = size - copyCount, startIndex = bytes.size - copyCount)
        return InetAddress.getByAddress(result)
    }

    fun maskAddress(address: InetAddress, prefixLength: Int): InetAddress {
        val bits = address.address.size * 8
        require(prefixLength in 0..bits) { "Invalid prefix length: $prefixLength" }
        val hostBits = bits - prefixLength
        val allOnes = BigInteger.ONE.shiftLeft(bits).subtract(BigInteger.ONE)
        val mask = if (hostBits == 0) allOnes else allOnes.shiftLeft(hostBits).and(allOnes)
        return fromBigInteger(toBigInteger(address).and(mask), bits)
    }

    /** Exact inclusive-range summarization, shared by parsing and route compilation. */
    fun rangeToNetworks(first: BigInteger, last: BigInteger, bits: Int): List<IpNetwork> {
        require(bits == 32 || bits == 128) { "Unsupported address size: $bits" }
        require(first.signum() >= 0 && last.signum() >= 0 && first <= last) {
            "Invalid IP range"
        }
        require(last.bitLength() <= bits) { "IP range is outside its family" }
        val addressSpace = BigInteger.ONE.shiftLeft(bits)
        var current = first
        val result = mutableListOf<IpNetwork>()
        while (current <= last) {
            val alignment = if (current.signum() == 0) {
                addressSpace
            } else {
                current.and(current.negate())
            }
            val remaining = last.subtract(current).add(BigInteger.ONE)
            val largestRemainingBlock = BigInteger.ONE.shiftLeft(remaining.bitLength() - 1)
            val size = alignment.min(largestRemainingBlock)
            val prefix = bits - (size.bitLength() - 1)
            result += IpNetwork(fromBigInteger(current, bits), prefix)
            current = current.add(size)
        }
        return result
    }
}
