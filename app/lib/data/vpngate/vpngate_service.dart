import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:csv/csv.dart';

/// Metadata from the public VPN Gate OpenVPN CSV feed. Presence in this feed
/// does not imply that L2TP, WireGuard or V2Ray is available on a server.
class VpnGateServer {
  const VpnGateServer({required this.host, required this.ip, required this.country,
    required this.ping, required this.speed, this.openVpnConfig});
  final String host;
  final String ip;
  final String country;
  final int? ping;
  final int? speed;
  final String? openVpnConfig;
}

class VpnGateService {
  static final Uri feed = Uri.https('www.vpngate.net', '/api/iphone/');
  static const _maxBytes = 16 * 1024 * 1024;

  Future<List<VpnGateServer>> fetch() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client.getUrl(feed).timeout(const Duration(seconds: 15));
      // Do not silently downgrade the feed to HTTP or follow untrusted redirects.
      request.followRedirects = false;
      final response = await request.close().timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) throw HttpException('VPN Gate HTTP ${response.statusCode}');
      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 15))) {
        if (bytes.length + chunk.length > _maxBytes) throw const FormatException('VPN Gate response too large');
        bytes.addAll(chunk);
      }
      return parse(utf8.decode(bytes));
    } finally {
      client.close(force: true);
    }
  }

  static List<VpnGateServer> parse(String text) {
    // The first line is a status marker; a starred line contains column names.
    final lines = const LineSplitter().convert(text);
    final header = lines.indexWhere((line) => line.startsWith('#HostName,'));
    if (header < 0) throw const FormatException('VPN Gate CSV header missing');
    final content = lines.skip(header).takeWhile((line) => line != '*').join('\n');
    final rows = const CsvToListConverter(shouldParseNumbers: false, eol: '\n').convert(content);
    final columns = rows.first.map((e) => e.toString().replaceFirst(RegExp(r'^#'), '')).toList();
    final indexes = {for (final name in ['HostName', 'IP', 'CountryLong', 'Ping', 'Speed']) name: columns.indexOf(name)};
    if (indexes.values.any((index) => index < 0)) throw const FormatException('VPN Gate CSV columns missing');
    final servers = <VpnGateServer>[];
    for (final row in rows.skip(1)) {
      if (row.length < columns.length) continue;
      String get(String column) => row[indexes[column]!].toString().trim();
      final host = get('HostName');
      final ip = get('IP');
      if (host.isEmpty || InternetAddress.tryParse(ip) == null) continue;
      servers.add(VpnGateServer(host: host, ip: ip, country: get('CountryLong'),
        ping: int.tryParse(get('Ping')), speed: int.tryParse(get('Speed')),
        openVpnConfig: columns.indexOf('OpenVPN_ConfigData_Base64') < 0
            ? null : get('OpenVPN_ConfigData_Base64')));
    }
    return servers;
  }
}
