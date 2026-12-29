package com.esmairo.vpnclient

import java.math.BigInteger
import java.net.InetAddress

/** A numeric IP network used by the native route planner. */
data class IpNetwork(val address: InetAddress, val prefixLength: Int) {
    val bits: Int get() = if (address.address.size == 4) 32 else 128
    val isIpv4: Boolean get() = address.address.size == 4

    fun contains(other: IpNetwork): Boolean {
        if (bits != other.bits || prefixLength > other.prefixLength) return false
        val shift = bits - prefixLength
        val mask = if (shift == 0) BigInteger.ONE.shiftLeft(bits).subtract(BigInteger.ONE)
        else BigInteger.ONE.shiftLeft(bits).subtract(BigInteger.ONE)
            .shiftLeft(shift).and(BigInteger.ONE.shiftLeft(bits).subtract(BigInteger.ONE))
        return IpRules.toBigInteger(address).and(mask) == IpRules.toBigInteger(other.address).and(mask)
    }

    override fun toString(): String = "${address.hostAddress}/$prefixLength"
}

/** Numeric IP/CIDR/range parsing and exact range-to-CIDR summarization. */
object IpRules {
    private val ipv4Pattern = Regex("^[0-9]+(?:\\.[0-9]+){3}$")
    private val ipv6Pattern = Regex("^[0-9A-Fa-f:]+(?::[0-9A-Fa-f:.]+)*%?[0-9A-Za-z_.-]*$")

    fun parseNumeric(address: String): InetAddress? {
        val value = address.trim()
        if (value.isEmpty() || value.any { it == '/' || it == '-' }) return null
        val numeric = when {
            value.contains(':') -> ipv6Pattern.matches(value)
            else -> ipv4Pattern.matches(value)
        }
        if (!numeric) return null
        return try {
            val parsed = InetAddress.getByName(value)
            if ((value.contains(':') && parsed.address.size != 16) ||
                (!value.contains(':') && parsed.address.size != 4)) null else parsed
        } catch (_: Exception) {
            null
        }
    }

    fun parseNetwork(target: String): IpNetwork? {
        val value = target.trim()
        val slash = value.lastIndexOf('/')
        val addressText = if (slash >= 0) value.substring(0, slash) else value
        val address = parseNumeric(addressText) ?: return null
        val bits = if (address.address.size == 4) 32 else 128
        val prefix = if (slash >= 0) {
            val parsed = value.substring(slash + 1).toIntOrNull() ?: return null
            if (parsed !in 0..bits) return null
            parsed
        } else bits
        return IpNetwork(mask(address, prefix), prefix)
    }

    fun parseRange(target: String): List<IpNetwork>? {
        val dash = target.indexOf('-')
        if (dash <= 0 || dash != target.lastIndexOf('-')) return null
        val start = parseNumeric(target.substring(0, dash)) ?: return null
        val end = parseNumeric(target.substring(dash + 1)) ?: return null
        if (start.address.size != end.address.size) return null
        val bits = if (start.address.size == 4) 32 else 128
        var first = toBigInteger(start)
        val last = toBigInteger(end)
        if (first > last) return null
        val result = mutableListOf<IpNetwork>()
        val addressSpace = BigInteger.ONE.shiftLeft(bits)
        val allOnes = addressSpace.subtract(BigInteger.ONE)
        while (first <= last) {
            val alignment = if (first.signum() == 0) addressSpace else first.and(first.negate())
            val remaining = last.subtract(first).add(BigInteger.ONE)
            val largestRemainingBlock = BigInteger.ONE.shiftLeft(remaining.bitLength() - 1)
            val size = alignment.min(largestRemainingBlock)
            val prefix = bits - (size.bitLength() - 1)
            result.add(IpNetwork(fromBigInteger(first, bits), prefix))
            first = first.add(size)
        }
        // Keep the compiler honest about malformed values; allOnes is used to
        // make the intended address-space bound explicit.
        check(allOnes.signum() >= 0)
        return result
    }

    /** Resolve a domain to numeric host routes. DNS failures are errors, never
     * silently converted into a direct route. */
    fun resolveDomain(domain: String): List<IpNetwork> {
        val addresses = InetAddress.getAllByName(domain.trim())
        if (addresses.isEmpty()) throw IllegalArgumentException("DNS returned no addresses for $domain")
        return addresses.map { address ->
            val bits = if (address.address.size == 4) 32 else 128
            IpNetwork(address, bits)
        }.distinct()
    }

    fun resolveTarget(target: String): List<IpNetwork> {
        val value = target.trim()
        if (value.isEmpty()) throw IllegalArgumentException("Empty rule target")
        parseRange(value)?.let { return it }
        parseNetwork(value)?.let { return listOf(it) }
        if (parseNumeric(value) != null) throw IllegalArgumentException("Invalid numeric IP: $value")
        return resolveDomain(value)
    }

    fun toBigInteger(address: InetAddress): BigInteger = BigInteger(1, address.address)

    fun fromBigInteger(value: BigInteger, bits: Int): InetAddress {
        val size = bits / 8
        val bytes = value.toByteArray()
        val result = ByteArray(size)
        val copyCount = minOf(size, bytes.size)
        bytes.copyInto(result, destinationOffset = size - copyCount, startIndex = bytes.size - copyCount)
        return InetAddress.getByAddress(result)
    }

    private fun mask(address: InetAddress, prefix: Int): InetAddress {
        val bits = address.address.size * 8
        val value = toBigInteger(address)
        val hostBits = bits - prefix
        val mask = if (hostBits == 0) BigInteger.ONE.shiftLeft(bits).subtract(BigInteger.ONE)
        else BigInteger.ONE.shiftLeft(bits).subtract(BigInteger.ONE)
            .shiftLeft(hostBits).and(BigInteger.ONE.shiftLeft(bits).subtract(BigInteger.ONE))
        return fromBigInteger(value.and(mask), bits)
    }
}
