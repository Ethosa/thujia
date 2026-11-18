import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/features/vpn/awg_config.dart';
import 'package:vpn_mastery/models/profile.dart';

void main() {
  test('buildConnectPayload passes full awg_conf to native AWG', () {
    const conf = '''
[Interface]
PrivateKey = yAnz5TF+lXXJte14tji3zlNOg30HBTIB2nDGuQ==
Address = 10.8.1.2/32
Jc = 4
Jmin = 40
Jmax = 70
[Peer]
PublicKey = pubKeyBase64=
Endpoint = 203.0.113.9:51820
AllowedIPs = 0.0.0.0/0
''';
    final json = AwgConfigBuilder.buildConnectPayload(
      Profile(
        id: '1',
        name: 'AWG test',
        protocol: ProxyProtocol.awg,
        server: '203.0.113.9',
        serverPort: 51820,
        outbound: {'type': 'awg', 'awg_conf': conf},
      ),
    );
    final map = jsonDecode(json) as Map<String, dynamic>;
    expect(map['awg_conf'], contains('Jc = 4'));
    expect(map['awg_conf'], contains('[Interface]'));
    expect(map['awg_conf'], contains('DNS = 1.1.1.1'));
    expect(map['awg_conf'], isNot(contains('::/0')));
  });

  test('ensureInterfaceDns keeps an existing DNS line', () {
    const conf = '''
[Interface]
PrivateKey = x
DNS = 8.8.8.8
[Peer]
PublicKey = y
Endpoint = 1.2.3.4:51820
''';
    expect(AwgConfigBuilder.ensureInterfaceDns(conf), contains('DNS = 8.8.8.8'));
    expect(
      AwgConfigBuilder.ensureInterfaceDns(conf),
      isNot(contains('1.0.0.1')),
    );
  });

  test('prepareNativeConf drops orphan IPv6 AllowedIPs', () {
    const conf = '''
[Interface]
PrivateKey = x
Address = 10.200.0.2/32
DNS = 1.1.1.1
[Peer]
PublicKey = y
Endpoint = host.example:27718
AllowedIPs = 0.0.0.0/0, ::/0
''';
    final out = AwgConfigBuilder.prepareNativeConf(conf);
    expect(out, contains('AllowedIPs = 0.0.0.0/0'));
    expect(out, isNot(contains('::/0')));
  });

  test('expandConcatenatedByteJunk splits AWG 2.0 I1 blob', () {
    const conf = '''
[Interface]
PrivateKey = x
Address = 10.200.0.2/32
I1 = <b 0x160301>
[Peer]
PublicKey = y
Endpoint = 1.2.3.4:27718
AllowedIPs = 0.0.0.0/0
''';
    final out = AwgConfigBuilder.prepareNativeConf(conf);
    expect(out, contains('I1 = <b 0x16><b 0x03><b 0x01>'));
    expect(out, isNot(contains('<b 0x160301>')));
  });

  test('restrictAllowedIps keeps Amnezia junk and replaces AllowedIPs', () {
    const conf = '''
[Interface]
PrivateKey = x
Address = 10.8.1.2/32
Jc = 4
Jmin = 40
[Peer]
PublicKey = y
Endpoint = 203.0.113.9:51820
AllowedIPs = 0.0.0.0/0
''';
    final out = AwgConfigBuilder.restrictAllowedIps(conf, [
      '142.250.1.1/32',
      '1.1.1.1/32',
    ]);
    expect(out, contains('Jc = 4'));
    expect(out, contains('AllowedIPs = 142.250.1.1/32, 1.1.1.1/32'));
    expect(out, isNot(contains('0.0.0.0/0')));
  });

  test('toSingboxTun maps AWG conf onto sing-box wireguard for probes', () {
    const conf = '''
[Interface]
PrivateKey = yAnz5TF+lXXJte14tji3zlNOg30HBTIB2nDGuQ==
Address = 10.8.1.2/32
Jc = 4
[Peer]
PublicKey = pubKeyBase64=
Endpoint = 203.0.113.9:51820
AllowedIPs = 0.0.0.0/0
PresharedKey = pskBase64=
''';
    expect(AwgConfigBuilder.hasAmneziaJunk(conf), isTrue);
    final json = AwgConfigBuilder.toSingboxTun(
      jsonEncode({'awg_conf': conf}),
    );
    expect(json, contains('"type":"wireguard"'));
    expect(json, contains('203.0.113.9'));
    expect(json, contains('pubKeyBase64='));
    expect(json, isNot(contains('"Jc"')));
  });
}
