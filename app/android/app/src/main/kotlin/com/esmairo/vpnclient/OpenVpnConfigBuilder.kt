package com.esmairo.vpnclient

/** Builds the ephemeral inline profile sent to OpenVPN for Android.
 * No returned value is persisted or logged by the Android bridge.
 */
object OpenVpnConfigBuilder {
    fun build(profile: Map<*, *>, credentials: Map<*, *>): String {
        val openvpn = profile["openvpn"] as? Map<*, *>
            ?: throw IllegalArgumentException("OpenVPN configuration is missing.")
        var config = (openvpn["configText"] as? String).orEmpty().trim()
        if (config.isEmpty()) throw IllegalArgumentException("OpenVPN configuration is empty.")

        fun safeSecret(name: String): String? {
            val value = credentials[name] as? String ?: return null
            require(!value.contains('\u0000')) { "OpenVPN secret contains an invalid NUL byte." }
            return value
        }

        val authUserPass = openvpn["authUserPass"] as? Boolean ?: false
        if (authUserPass) {
            val username = (profile["username"] as? String).orEmpty()
            val password = safeSecret("password").orEmpty()
            require(username.isNotBlank() && password.isNotEmpty()) {
                "OpenVPN username/password is missing from secure storage."
            }
            require(!username.contains('\n') && !username.contains('\r') &&
                !password.contains('\n') && !password.contains('\r')
            ) { "OpenVPN username/password cannot contain line breaks." }
            val directive = Regex(
                "(?im)^\\s*(?:--)?auth-user-pass\\s*$",
            )
            require(directive.containsMatchIn(config)) {
                "OpenVPN auth-user-pass metadata does not match the profile."
            }
            config = config.replaceFirst(
                directive,
                "<auth-user-pass>\n$username\n$password\n</auth-user-pass>",
            )
        }

        val blocks = listOf(
            Triple("hasPrivateKey", "openvpnPrivateKey", "key"),
            Triple("hasTlsAuthKey", "openvpnTlsAuthKey", "tls-auth"),
            Triple("hasTlsCryptKey", "openvpnTlsCryptKey", "tls-crypt"),
            Triple("hasPkcs12", "openvpnPkcs12", "pkcs12"),
        )
        for ((flag, credentialName, tag) in blocks) {
            if (openvpn[flag] as? Boolean != true) continue
            val value = safeSecret(credentialName)
            require(!value.isNullOrBlank()) {
                "OpenVPN $tag material is missing from secure storage."
            }
            config += "\n<$tag>\n${value.trim()}\n</$tag>"
        }
        // OpenVPN for Android intentionally owns the actual VpnService. This
        // adapter never adds platform-specific directives which that parser
        // would silently ignore.
        return "$config\n"
    }
}
