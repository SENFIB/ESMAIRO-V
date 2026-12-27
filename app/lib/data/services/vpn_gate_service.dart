import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:esmairo_v/core/models/vpn_profile.dart';

class VpnGateDiscoveryException implements Exception {
  final String message;
  const VpnGateDiscoveryException(this.message);

  @override
  String toString() => message;
}

class VpnGateServer {
  final String hostname;
  final String ip;
  final String countryName;
  final String countryCode;
  final int? latencyMs;
  final int score;
  final int activeSessions;
  final String openVpnConfig;

  const VpnGateServer({
    required this.hostname,
    required this.ip,
    required this.countryName,
    required this.countryCode,
    required this.latencyMs,
    required this.score,
    required this.activeSessions,
    required this.openVpnConfig,
  });

  List<VpnType> get publishedFormats => [
        VpnType.softEther,
        if (openVpnConfig.isNotEmpty) VpnType.openvpn,
      ];
}

/// Fetches the official, free VPN Gate CSV endpoint directly. No proprietary
/// service, synthetic availability, or synthetic latency is used.
class VpnGateService {
  static final Uri officialServerList =
      Uri.https('www.vpngate.net', '/api/iphone/');

  final HttpClient _client;

  VpnGateService({HttpClient? client}) : _client = client ?? HttpClient();

  Future<List<VpnGateServer>> discover() async {
    try {
      final request = await _client
          .getUrl(officialServerList)
          .timeout(const Duration(seconds: 15));
      request.headers.set(HttpHeaders.userAgentHeader, 'ESMAIRO-V/0.2');
      final response = await request.close().timeout(const Duration(seconds: 20));
      if (response.statusCode != HttpStatus.ok) {
        throw VpnGateDiscoveryException(
          'VPN Gate returned HTTP ${response.statusCode}.',
        );
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 20))) {
        bytes.addAll(chunk);
        if (bytes.length > 12 * 1024 * 1024) {
          throw const VpnGateDiscoveryException(
            'VPN Gate response exceeded the 12 MiB safety limit.',
          );
        }
      }
      return parseCsv(utf8.decode(bytes, allowMalformed: false));
    } on VpnGateDiscoveryException {
      rethrow;
    } on TimeoutException {
      throw const VpnGateDiscoveryException('VPN Gate discovery timed out.');
    } on SocketException catch (error) {
      throw VpnGateDiscoveryException(
        'VPN Gate discovery failed: ${error.message}',
      );
    } on FormatException {
      throw const VpnGateDiscoveryException(
        'VPN Gate returned malformed text or configuration data.',
      );
    }
  }

  static List<VpnGateServer> parseCsv(String body) {
    final rows = const LineSplitter()
        .convert(body)
        .where((line) => line.trim().isNotEmpty)
        .toList();
    final headerIndex = rows.indexWhere((line) => line.startsWith('#HostName,'));
    if (headerIndex < 0) {
      throw const VpnGateDiscoveryException(
        'VPN Gate response did not contain the expected CSV header.',
      );
    }
    final headers = _parseCsvRow(rows[headerIndex])
        .map((value) => value.replaceFirst('#', ''))
        .toList();
    final servers = <VpnGateServer>[];
    for (final line in rows.skip(headerIndex + 1)) {
      if (line.startsWith('*')) break;
      final values = _parseCsvRow(line);
      if (values.length != headers.length) continue;
      final row = <String, String>{
        for (var index = 0; index < headers.length; index++)
          headers[index]: values[index],
      };
      final hostname = row['HostName']?.trim() ?? '';
      final ip = row['IP']?.trim() ?? '';
      if (hostname.isEmpty || InternetAddress.tryParse(ip) == null) continue;
      var openVpn = '';
      final encoded = row['OpenVPN_ConfigData_Base64'] ?? '';
      if (encoded.isNotEmpty) {
        try {
          openVpn = utf8.decode(base64.decode(encoded));
        } on FormatException {
          // Keep the server, but do not advertise a malformed format.
        }
      }
      servers.add(VpnGateServer(
        hostname: hostname,
        ip: ip,
        countryName: row['CountryLong']?.trim() ?? '',
        countryCode: row['CountryShort']?.trim() ?? '',
        latencyMs: _parseLatency(row['Ping']),
        score: int.tryParse(row['Score'] ?? '') ?? 0,
        activeSessions: int.tryParse(row['NumVpnSessions'] ?? '') ?? 0,
        openVpnConfig: openVpn,
      ));
    }
    servers.sort((a, b) => b.score.compareTo(a.score));
    return servers;
  }

  static int? _parseLatency(String? input) {
    if (input == null) return null;
    final match = RegExp(r'(\d+)').firstMatch(input);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  static List<String> _parseCsvRow(String line) {
    final values = <String>[];
    final buffer = StringBuffer();
    var quoted = false;
    for (var index = 0; index < line.length; index++) {
      final character = line[index];
      if (character == '"') {
        if (quoted && index + 1 < line.length && line[index + 1] == '"') {
          buffer.write('"');
          index++;
        } else {
          quoted = !quoted;
        }
      } else if (character == ',' && !quoted) {
        values.add(buffer.toString());
        buffer.clear();
      } else {
        buffer.write(character);
      }
    }
    values.add(buffer.toString());
    return values;
  }

  void close() => _client.close(force: true);
}
