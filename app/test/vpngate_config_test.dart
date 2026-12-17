import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:esmairo_v/data/vpngate/vpngate_config.dart';

String encode(String s) => base64.encode(utf8.encode(s));
void main() {
  const ca = '<ca>\n-----BEGIN CERTIFICATE-----\nAAAA\n-----END CERTIFICATE-----\n</ca>';
  test('reconstructs a safe profile and ignores dangerous commands', () {
    final result = VpnGateConfig.build(ip: '192.0.2.1', encoded: encode(
      'proto tcp\nremote evil.example 443\nscript-security 3\nup /tmp/evil\nplugin /tmp/lib.so\n$ca'));
    expect(result, contains('remote 192.0.2.1 443'));
    expect(result, isNot(contains('script-security')));
    expect(result, isNot(contains('/tmp/evil')));
    expect(result, isNot(contains('plugin')));
    expect(result, contains('<ca>'));
  });
  test('rejects invalid endpoint and unsupported blocks', () {
    expect(() => VpnGateConfig.build(ip: 'not-an-ip', encoded: encode('proto tcp\nremote x 443\n$ca')), throwsFormatException);
    expect(() => VpnGateConfig.build(ip: '192.0.2.1', encoded: encode('proto tcp\nremote x 443\n<config>\nx\n</config>\n$ca')), throwsFormatException);
  });
}
