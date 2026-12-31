package com.esmairo.vpnclient

/** Numeric host and UDP port used by the strongSwan IKEv2 profile. */
data class Ikev2Endpoint(val host: String, val port: Int)

/** Parses endpoints without invoking a DNS resolver. */
object Ikev2EndpointParser {
    fun parse(server: String): Ikev2Endpoint {
        require(server.isNotEmpty()) { "Empty IKEv2 server" }
        require(server.none { it.isWhitespace() || it == '\u0000' }) {
            "IKEv2 server contains whitespace or a control character"
        }
        if (server.startsWith("[")) {
            val close = server.indexOf(']')
            require(close > 1) { "Invalid bracketed IPv6 IKEv2 server" }
            val host = server.substring(1, close)
            val address = IpRules.parseNumeric(host)
            require(address != null && address.address.size == 16) {
                "Invalid bracketed IPv6 IKEv2 server"
            }
            val rest = server.substring(close + 1)
            require(rest.isEmpty() || rest.startsWith(":")) { "Invalid IKEv2 server port" }
            val port = if (rest.isEmpty()) 500 else rest.substring(1).toIntOrNull()
                ?: throw IllegalArgumentException("Invalid IKEv2 server port")
            require(port in 1..65535) { "IKEv2 port is out of range" }
            return Ikev2Endpoint(host, port)
        }
        val colons = server.count { it == ':' }
        if (colons == 0) {
            // A normal DNS name or IPv4 literal uses the IKEv2 default port.
            // Reject ambiguous malformed numeric input instead of allowing a
            // resolver fallback.
            if (server.all { it.isDigit() || it == '.' }) {
                require(IpRules.parseNumeric(server)?.address?.size == 4) {
                    "Invalid IPv4 IKEv2 server"
                }
            }
            return Ikev2Endpoint(server, 500)
        }
        if (colons == 1) {
            val parts = server.split(':', limit = 2)
            require(parts[0].isNotEmpty()) { "Empty IKEv2 server" }
            if (parts[0].all { it.isDigit() || it == '.' }) {
                require(IpRules.parseNumeric(parts[0])?.address?.size == 4) {
                    "Invalid IPv4 IKEv2 server"
                }
            }
            val port = parts[1].toIntOrNull()
                ?: throw IllegalArgumentException("Invalid IKEv2 server port")
            require(port in 1..65535) { "IKEv2 port is out of range" }
            return Ikev2Endpoint(parts[0], port)
        }
        // More than one colon is an unbracketed IPv6 literal. Validate it
        // numerically; never pass an arbitrary colon-containing hostname to
        // strongSwan's resolver.
        val address = IpRules.parseNumeric(server)
        require(address != null && address.address.size == 16) {
            "Invalid unbracketed IPv6 IKEv2 server"
        }
        return Ikev2Endpoint(server, 500)
    }
}
