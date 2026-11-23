import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/services/diag_redact.dart';

void main() {
  test('redactUriForLog hides mtproto secret', () {
    const uri =
        'tg://proxy?server=1.2.3.4&port=443&secret=deadbeef';
    expect(redactUriForLog(uri), isNot(contains('deadbeef')));
    expect(redactUriForLog(uri), contains('secret='));
  });

  test('redactUriForLog hides share-link credentials in userinfo', () {
    const vless =
        'vless://0f1e2d3c-aaaa-bbbb-cccc-1234567890ab@host.example:443?type=ws#Node';
    final redacted = redactUriForLog(vless);
    expect(redacted, isNot(contains('0f1e2d3c')));
    expect(redacted, contains('vless://***@host.example:443'));

    const hy2 = 'hysteria2://s3cretPass@host.example:443?sni=a.com';
    expect(redactUriForLog(hy2), isNot(contains('s3cretPass')));

    const ss = 'ss://YWVzOnBhc3M@host.example:8388#Node';
    expect(redactUriForLog(ss), isNot(contains('YWVzOnBhc3M')));
  });

  test('redactUriForLog keeps the host and port readable', () {
    const uri = 'trojan://pw@host.example:8443?security=tls&sni=host.example#N';
    final redacted = redactUriForLog(uri);
    expect(redacted, contains('host.example:8443'));
    expect(redacted, isNot(contains('pw@')));
  });
}
