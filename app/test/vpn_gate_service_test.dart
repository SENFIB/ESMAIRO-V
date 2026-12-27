import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:esmairo_v/core/models/vpn_profile.dart';
import 'package:esmairo_v/data/services/vpn_gate_service.dart';

void main() {
  test('parses only formats actually present in official CSV data', () {
    final config = base64.encode(utf8.encode('client\nremote 203.0.113.5 1194'));
    final csv = '#HostName,IP,Score,Ping,Speed,CountryLong,CountryShort,NumVpnSessions,Uptime,TotalUsers,TotalTraffic,LogType,Operator,Message,OpenVPN_ConfigData_Base64\n'
        'vpn.example,203.0.113.5,100,25 ms,1000,Japan,JP,4,1,2,3,,operator,,${config}\n'
        '*\n';
    final servers = VpnGateService.parseCsv(csv);
    expect(servers, hasLength(1));
    expect(servers.single.latencyMs, 25);
    expect(servers.single.publishedFormats, contains(VpnType.openvpn));
    expect(servers.single.openVpnConfig, contains('remote 203.0.113.5'));
  });

  test('malformed OpenVPN payload is not advertised', () {
    final csv = '#HostName,IP,Score,Ping,Speed,CountryLong,CountryShort,NumVpnSessions,Uptime,TotalUsers,TotalTraffic,LogType,Operator,Message,OpenVPN_ConfigData_Base64\n'
        'vpn.example,203.0.113.5,100,,1000,Japan,JP,4,1,2,3,,operator,,%%%\n'
        '*\n';
    final server = VpnGateService.parseCsv(csv).single;
    expect(server.publishedFormats, isNot(contains(VpnType.openvpn)));
    expect(server.publishedFormats, contains(VpnType.softEther));
  });
}
