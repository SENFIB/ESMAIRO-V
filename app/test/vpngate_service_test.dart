import 'package:flutter_test/flutter_test.dart';
import 'package:esmairo_v/data/vpngate/vpngate_service.dart';

void main() {
  test('parses feed by header and ignores invalid IP', () {
    const input = '*vpn_servers\r\n#HostName,IP,CountryLong,Ping,Speed,Other\r\n'
        'server.example,192.0.2.1,"United States",12,1000000,x\r\n'
        'bad,not-an-ip,Japan,1,2,x\r\n*\r\n';
    final servers = VpnGateService.parse(input);
    expect(servers.length, 1);
    expect(servers.single.country, 'United States');
    expect(servers.single.ip, '192.0.2.1');
  });
  test('rejects feed without a known header', () {
    expect(() => VpnGateService.parse('not csv'), throwsFormatException);
  });
}
