/// Fail-closed OpenVPN profile inspection and secret extraction.
///
/// ESMAIRO V stores only non-secret `.ovpn` text in profile metadata. Inline
/// credentials and key material are extracted before persistence and restored
/// only in the native connection payload.
class OpenVpnProfileIssue {
  final String code;
  final String message;

  const OpenVpnProfileIssue(this.code, this.message);
}

class OpenVpnPreparedProfile {
  final String configText;
  final bool authUserPass;
  final String? embeddedUsername;
  final String? embeddedPassword;
  final Map<String, String> secretBlocks;

  const OpenVpnPreparedProfile({
    required this.configText,
    required this.authUserPass,
    required this.embeddedUsername,
    required this.embeddedPassword,
    required this.secretBlocks,
  });

  bool get hasPrivateKey => secretBlocks.containsKey('key');
  bool get hasTlsAuthKey => secretBlocks.containsKey('tls-auth');
  bool get hasTlsCryptKey => secretBlocks.containsKey('tls-crypt');
  bool get hasPkcs12 => secretBlocks.containsKey('pkcs12');
}

class OpenVpnProfileInspector {
  OpenVpnProfileInspector._();

  static const _secretTags = {'key', 'tls-auth', 'tls-crypt', 'pkcs12'};
  static const _publicTags = {'ca', 'cert', 'crl-verify', 'extra-certs'};

  // This allow-list is intentionally narrower than the complete OpenVPN
  // grammar. Unknown directives are rejected rather than silently relying on
  // platform-specific parser behaviour. It covers ordinary community,
  // VPN Gate, and Windscribe client profiles.
  static const _supportedDirectives = {
    'auth',
    'auth-nocache',
    'auth-retry',
    'auth-user-pass',
    'ca',
    'cert',
    'cipher',
    'client',
    'comp-lzo',
    'compress',
    'connect-retry',
    'connect-retry-max',
    'connect-timeout',
    'crl-verify',
    'data-ciphers',
    'data-ciphers-fallback',
    'dev',
    'dev-type',
    'dhcp-option',
    'disable-dco',
    'explicit-exit-notify',
    'fast-io',
    'float',
    'fragment',
    'hand-window',
    'http-proxy',
    'http-proxy-option',
    'http-proxy-retry',
    'http-proxy-timeout',
    'ifconfig',
    'ifconfig-ipv6',
    'keepalive',
    'key',
    'key-direction',
    'link-mtu',
    'lport',
    'mssfix',
    'mute',
    'mute-replay-warnings',
    'nobind',
    'ns-cert-type',
    'peer-fingerprint',
    'persist-key',
    'persist-remote-ip',
    'persist-tun',
    'ping',
    'ping-exit',
    'ping-restart',
    'pkcs12',
    'port',
    'proto',
    'proto-force',
    'pull',
    'pull-filter',
    'push-peer-info',
    'rcvbuf',
    'remote',
    'remote-cert-eku',
    'remote-cert-ku',
    'remote-cert-tls',
    'remote-random',
    'remote-random-hostname',
    'reneg-sec',
    'resolv-retry',
    'route',
    'route-ipv6',
    'route-metric',
    'route-nopull',
    'server-poll-timeout',
    'setenv',
    'sndbuf',
    'socket-flags',
    'socks-proxy',
    'socks-proxy-retry',
    'tcp-queue-limit',
    'tls-auth',
    'tls-cert-profile',
    'tls-cipher',
    'tls-ciphersuites',
    'tls-client',
    'tls-crypt',
    'tls-version-max',
    'tls-version-min',
    'topology',
    'tran-window',
    'tun-mtu',
    'verb',
    'verify-x509-name',
  };

  static const _explicitlyUnsupported = {
    'askpass',
    'auth-user-pass-verify',
    'block-outside-dns',
    'config',
    'daemon',
    'down',
    'down-pre',
    'engine',
    'group',
    'ipchange',
    'learn-address',
    'log',
    'log-append',
    'management',
    'management-client',
    'management-client-auth',
    'management-external-key',
    'management-hold',
    'management-query-passwords',
    'management-query-proxy',
    'management-query-remote',
    'plugin',
    'route-pre-down',
    'route-up',
    'script-security',
    'status',
    'syslog',
    'tls-server',
    'tmp-dir',
    'up',
    'user',
  };

  static OpenVpnPreparedProfile prepareForSecureStorage(String source) {
    var text = source.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final secrets = <String, String>{};

    for (final tag in _secretTags) {
      final pattern = RegExp(
        '<$tag(?:\\s+[^>]*)?>\\s*\\n([\\s\\S]*?)\\n\\s*</$tag\\s*>',
        caseSensitive: false,
      );
      final matches = pattern.allMatches(text).toList();
      if (matches.length > 1) {
        throw FormatException('OpenVPN contains more than one <$tag> block.');
      }
      if (matches.isNotEmpty) {
        final value = matches.single.group(1)?.trim() ?? '';
        if (value.isEmpty) {
          throw FormatException('OpenVPN <$tag> block is empty.');
        }
        secrets[tag] = value;
        text = text.replaceRange(matches.single.start, matches.single.end, '');
      }
    }

    String? embeddedUsername;
    String? embeddedPassword;
    final authBlock = RegExp(
      r'<auth-user-pass>\s*\n([\s\S]*?)\n\s*</auth-user-pass\s*>',
      caseSensitive: false,
    );
    final authMatches = authBlock.allMatches(text).toList();
    if (authMatches.length > 1) {
      throw const FormatException(
        'OpenVPN contains more than one <auth-user-pass> block.',
      );
    }
    if (authMatches.isNotEmpty) {
      final values = (authMatches.single.group(1) ?? '').split('\n');
      if (values.length < 2 || values[0].trim().isEmpty || values[1].isEmpty) {
        throw const FormatException(
          'Inline OpenVPN authentication must contain username and password.',
        );
      }
      embeddedUsername = values[0].trim();
      embeddedPassword = values[1];
      text = text.replaceRange(
        authMatches.single.start,
        authMatches.single.end,
        'auth-user-pass',
      );
    }

    text = text
        .split('\n')
        .map((line) => line.trimRight())
        .where((line) => line.isNotEmpty)
        .join('\n')
        .trim();
    final authUserPass = RegExp(
      r'^\s*(?:--)?auth-user-pass(?:\s|$)',
      multiLine: true,
      caseSensitive: false,
    ).hasMatch(text);
    return OpenVpnPreparedProfile(
      configText: '$text\n',
      authUserPass: authUserPass,
      embeddedUsername: embeddedUsername,
      embeddedPassword: embeddedPassword,
      secretBlocks: secrets,
    );
  }

  static List<OpenVpnProfileIssue> validate(
    String source, {
    bool hasPrivateKey = false,
    bool hasTlsAuthKey = false,
    bool hasTlsCryptKey = false,
    bool hasPkcs12 = false,
  }) {
    final text = source.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final issues = <OpenVpnProfileIssue>[];
    if (text.trim().isEmpty) {
      return const [
        OpenVpnProfileIssue('CONFIG_REQUIRED', 'An OpenVPN configuration is required.'),
      ];
    }
    if (text.length > 1024 * 1024) {
      issues.add(const OpenVpnProfileIssue(
        'PROFILE_TOO_LARGE',
        'The OpenVPN profile exceeds the 1 MiB import limit.',
      ));
      return issues;
    }

    final seen = <String>[];
    String? activeTag;
    for (final raw in text.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty || line.startsWith('#') || line.startsWith(';')) continue;
      final close = RegExp(r'^</([A-Za-z0-9_-]+)\s*>$').firstMatch(line);
      if (close != null) {
        if (activeTag != close.group(1)?.toLowerCase()) {
          issues.add(const OpenVpnProfileIssue(
            'MALFORMED_INLINE_BLOCK',
            'The OpenVPN profile contains a mismatched inline block.',
          ));
        }
        activeTag = null;
        continue;
      }
      if (activeTag != null) continue;
      final open = RegExp(r'^<([A-Za-z0-9_-]+)(?:\s+[^>]*)?>$').firstMatch(line);
      if (open != null) {
        final tag = open.group(1)!.toLowerCase();
        if (!_publicTags.contains(tag) && !_secretTags.contains(tag)) {
          issues.add(OpenVpnProfileIssue(
            'UNSUPPORTED_DIRECTIVE',
            'Unsupported OpenVPN inline block: <$tag>.',
          ));
        }
        activeTag = tag;
        continue;
      }
      if (line.startsWith('<') || line.startsWith('</')) {
        issues.add(const OpenVpnProfileIssue(
          'MALFORMED_INLINE_BLOCK',
          'The OpenVPN profile contains a malformed inline block marker.',
        ));
        continue;
      }
      final directive = line
          .split(RegExp(r'\s+'))
          .first
          .replaceFirst(RegExp(r'^--'), '')
          .toLowerCase();
      seen.add(directive);
      if (_explicitlyUnsupported.contains(directive)) {
        issues.add(OpenVpnProfileIssue(
          'UNSUPPORTED_DIRECTIVE',
          'OpenVPN directive "$directive" is not supported by ESMAIRO V.',
        ));
      } else if (!_supportedDirectives.contains(directive)) {
        issues.add(OpenVpnProfileIssue(
          'UNSUPPORTED_DIRECTIVE',
          'Unknown OpenVPN directive "$directive" was rejected instead of being ignored.',
        ));
      }
      if ({'ca', 'cert', 'key', 'pkcs12', 'tls-auth', 'tls-crypt', 'crl-verify'}
          .contains(directive)) {
        issues.add(OpenVpnProfileIssue(
          'EXTERNAL_FILE_REFERENCE',
          'OpenVPN "$directive" file references are not portable; use an inline block.',
        ));
      }
      if (directive == 'auth-user-pass' &&
          line.split(RegExp(r'\s+')).length > 1) {
        issues.add(const OpenVpnProfileIssue(
          'PRIVATE_MATERIAL_REFERENCE',
          'OpenVPN credential files are not supported; credentials must use secure storage.',
        ));
      }
    }
    if (activeTag != null) {
      issues.add(const OpenVpnProfileIssue(
        'MALFORMED_INLINE_BLOCK',
        'The OpenVPN profile contains an unclosed inline block.',
      ));
    }
    if (!seen.contains('client') && !seen.contains('tls-client')) {
      issues.add(const OpenVpnProfileIssue(
        'CLIENT_MODE_REQUIRED',
        'The OpenVPN profile must explicitly enable client mode.',
      ));
    }
    if (!seen.contains('remote')) {
      issues.add(const OpenVpnProfileIssue(
        'REMOTE_REQUIRED',
        'The OpenVPN profile must contain at least one remote endpoint.',
      ));
    }
    final devLines = text.split('\n').where(
          (line) => RegExp(r'^\s*(?:--)?dev(?:-type)?\s+', caseSensitive: false)
              .hasMatch(line),
        );
    if (devLines.any((line) => RegExp(r'\btap\b', caseSensitive: false).hasMatch(line))) {
      issues.add(const OpenVpnProfileIssue(
        'TAP_UNSUPPORTED',
        'TAP/bridged OpenVPN profiles are not supported; use a TUN profile.',
      ));
    }
    if (!seen.contains('remote-cert-tls') &&
        !seen.contains('verify-x509-name') &&
        !seen.contains('peer-fingerprint')) {
      issues.add(const OpenVpnProfileIssue(
        'SERVER_IDENTITY_REQUIRED',
        'The OpenVPN profile must verify the server identity (for example remote-cert-tls server).',
      ));
    }
    if (seen.contains('key') && !hasPrivateKey) {
      issues.add(const OpenVpnProfileIssue(
        'PRIVATE_KEY_REQUIRED',
        'The referenced OpenVPN private key is missing from secure storage.',
      ));
    }
    if (seen.contains('tls-auth') && !hasTlsAuthKey) {
      issues.add(const OpenVpnProfileIssue(
        'TLS_KEY_REQUIRED',
        'The OpenVPN tls-auth key is missing from secure storage.',
      ));
    }
    if (seen.contains('tls-crypt') && !hasTlsCryptKey) {
      issues.add(const OpenVpnProfileIssue(
        'TLS_KEY_REQUIRED',
        'The OpenVPN tls-crypt key is missing from secure storage.',
      ));
    }
    if (seen.contains('pkcs12') && !hasPkcs12) {
      issues.add(const OpenVpnProfileIssue(
        'PKCS12_REQUIRED',
        'The OpenVPN PKCS#12 material is missing from secure storage.',
      ));
    }
    return issues;
  }
}
