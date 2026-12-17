import 'dart:convert';
import 'dart:io';

/// Reconstruct a minimal OpenVPN profile instead of executing untrusted feed
/// directives. No scripts, plugins, external files, proxies or arbitrary options.
class VpnGateConfig {
  static String build({required String encoded, required String ip}) {
    if (InternetAddress.tryParse(ip)?.type != InternetAddressType.IPv4) {
      throw const FormatException('Invalid VPN Gate IPv4 address');
    }
    if (encoded.isEmpty || encoded.length > 200000) {
      throw const FormatException('Invalid VPN Gate configuration size');
    }
    final input = utf8.decode(base64.decode(encoded));
    final lines = const LineSplitter().convert(input);
    String? protocol;
    int? port;
    final blocks = <String, List<String>>{};
    String? active;
    for (final original in lines) {
      final line = original.trim();
      if (line.isEmpty || line.startsWith('#') || line.startsWith(';')) continue;
      if (active != null) {
        if (line == '</$active>') { active = null; continue; }
        // Only PEM alphabet and markers are allowed inside the inline blocks.
        if (!RegExp(r'^[A-Za-z0-9+/= -]+$').hasMatch(line)) {
          throw const FormatException('Invalid certificate block');
        }
        blocks[active]!.add(line);
        continue;
      }
      if (line.startsWith('<')) {
        final m = RegExp(r'^<(ca|cert|key)>$').firstMatch(line);
        if (m == null || blocks.containsKey(m[1])) throw const FormatException('Unsupported inline block');
        active = m[1]!;
        blocks[active] = [];
        continue;
      }
      final parts = line.split(RegExp(r'\s+'));
      if (parts.first == 'proto') {
        if (parts.length != 2 || protocol != null) throw const FormatException('Invalid protocol');
        switch (parts[1]) {
          case 'tcp': case 'tcp-client': protocol = 'tcp-client'; break;
          case 'udp': protocol = 'udp'; break;
          default: throw const FormatException('Unsupported protocol');
        }
      } else if (parts.first == 'remote') {
        if (parts.length != 3 || port != null) throw const FormatException('Invalid endpoint');
        port = int.tryParse(parts[2]);
        if (port == null || port < 1 || port > 65535) throw const FormatException('Invalid port');
      }
      // All other directives are deliberately discarded, including scripts.
    }
    if (active != null || protocol == null || port == null || !blocks.containsKey('ca')) {
      throw const FormatException('Incomplete VPN Gate profile');
    }
    bool validPem(String type, List<String> content) {
      final kind = type == 'key' ? 'PRIVATE KEY' : 'CERTIFICATE';
      final joined = content.join('\n');
      return joined.contains('-----BEGIN $kind-----') && joined.contains('-----END $kind-----') ||
        (type == 'key' && joined.contains('-----BEGIN RSA PRIVATE KEY-----') &&
         joined.contains('-----END RSA PRIVATE KEY-----'));
    }
    for (final entry in blocks.entries) {
      if (!validPem(entry.key, entry.value)) throw const FormatException('Invalid PEM');
    }
    if (blocks.containsKey('cert') != blocks.containsKey('key')) {
      throw const FormatException('Incomplete client certificate');
    }
    final result = StringBuffer('client\ndev tun\nproto $protocol\nremote $ip $port\n'
        'nobind\npersist-key\npersist-tun\nresolv-retry infinite\n'
        'cipher AES-128-CBC\nauth SHA1\nremote-cert-tls server\nverb 3\n');
    for (final entry in blocks.entries) {
      result.write('<${entry.key}>\n${entry.value.join('\n')}\n</${entry.key}>\n');
    }
    return result.toString();
  }
}
