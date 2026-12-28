import 'package:flutter_test/flutter_test.dart';
import 'package:esmairo_v/core/engine/openvpn_profile.dart';

void main() {
  const validProfile = '''
client
dev tun
proto udp
remote vpn.example.test 1194
remote-cert-tls server
<ca>
-----BEGIN CERTIFICATE-----
CA MATERIAL
-----END CERTIFICATE-----
</ca>
''';

  test('valid inline profile is accepted', () {
    expect(OpenVpnProfileInspector.validate(validProfile), isEmpty);
  });

  test('secret blocks and inline authentication are extracted before storage', () {
    final prepared = OpenVpnProfileInspector.prepareForSecureStorage('''
$validProfile
auth-user-pass
<auth-user-pass>
alice
secret-password
</auth-user-pass>
<key>
PRIVATE KEY MATERIAL
</key>
''');

    expect(prepared.embeddedUsername, 'alice');
    expect(prepared.embeddedPassword, 'secret-password');
    expect(prepared.hasPrivateKey, isTrue);
    expect(prepared.authUserPass, isTrue);
    expect(prepared.configText, isNot(contains('secret-password')));
    expect(prepared.configText, isNot(contains('PRIVATE KEY MATERIAL')));
    expect(prepared.configText, contains('auth-user-pass'));
  });

  test('unknown and explicitly unsupported directives are fail-closed', () {
    for (final directive in ['management 127.0.0.1', 'made-up-directive value']) {
      final issues = OpenVpnProfileInspector.validate(
        '$validProfile\n$directive\n',
      );
      expect(
        issues.map((issue) => issue.code),
        contains('UNSUPPORTED_DIRECTIVE'),
      );
    }
  });

  test('external files and credential files are rejected', () {
    final issues = OpenVpnProfileInspector.validate(
      '$validProfile\nca ca.crt\nauth-user-pass credentials.txt\n',
    );
    final codes = issues.map((issue) => issue.code).toSet();
    expect(codes, contains('EXTERNAL_FILE_REFERENCE'));
    expect(codes, contains('PRIVATE_MATERIAL_REFERENCE'));
  });

  test('malformed blocks and missing server identity are rejected', () {
    final malformed = OpenVpnProfileInspector.validate(
      '$validProfile\n<ca>\nunterminated\n',
    );
    expect(
      malformed.map((issue) => issue.code),
      contains('MALFORMED_INLINE_BLOCK'),
    );

    final noIdentity = OpenVpnProfileInspector.validate('''
client
remote vpn.example.test 1194
''');
    expect(
      noIdentity.map((issue) => issue.code),
      contains('SERVER_IDENTITY_REQUIRED'),
    );
  });

  test('missing secure key material is reported', () {
    final issues = OpenVpnProfileInspector.validate(
      '$validProfile\nkey private.key\n',
      hasPrivateKey: false,
    );
    expect(
      issues.map((issue) => issue.code),
      contains('PRIVATE_KEY_REQUIRED'),
    );
  });
}
