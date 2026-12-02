import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/features/subscription/awg_subscription_parser.dart';
import 'package:vpn_mastery/features/subscription/subscription_kind.dart';
import 'package:vpn_mastery/features/subscription/subscription_parser.dart';
import 'package:vpn_mastery/features/subscription/uri_parsers.dart';
import 'package:vpn_mastery/models/profile.dart';

void main() {
  test('detects AWG subscription URLs', () {
    expect(
      SubscriptionKind.isAwgUrl('https://panel.example:2096/awg/ethosa'),
      isTrue,
    );
    expect(
      SubscriptionKind.isAwgUrl(
        'https://panel.example:2096/awg/ethosa?format=vpn',
      ),
      isTrue,
    );
    expect(
      SubscriptionKind.isAwgUrl('https://panel.example:2096/sub/ethosa'),
      isFalse,
    );
  });

  test('parses AWG wireguard conf with obfuscation keys', () {
    const conf = '''
[Interface]
PrivateKey = abc=
Address = 10.8.0.2/32
Jc = 4
Jmin = 40
Jmax = 70
S1 = 0
S2 = 0
H1 = 1
H2 = 2

[Peer]
PublicKey = xyz=
Endpoint = 203.0.113.10:51820
AllowedIPs = 0.0.0.0/0
''';
    final profiles = AwgSubscriptionParser.parse(conf);
    expect(profiles, hasLength(1));
    expect(profiles.first.protocol, ProxyProtocol.awg);
    expect(profiles.first.server, '203.0.113.10');
    expect(profiles.first.serverPort, 51820);
    expect(profiles.first.outbound['awg_conf'], contains('Jc = 4'));
  });

  test('parseSubscription routes /awg/ URL to AWG parser', () {
    const conf = '''
[Interface]
PrivateKey = abc=
Jc = 3
[Peer]
PublicKey = xyz=
Endpoint = 1.2.3.4:51820
AllowedIPs = 0.0.0.0/0
''';
    final profiles = SubscriptionParser.parseSubscription(
      conf,
      subscriptionUrl: 'https://host/awg/user1',
    );
    expect(profiles.first.protocol, ProxyProtocol.awg);
  });

  test('parses lucx-ui amneziawg:// share link into awg_conf', () {
    const link =
        'amneziawg://abcPRIVATEKEY012345678901234567890123=@host.example:27718'
        '?address=10.200.0.2%2F32&dns=1.1.1.1&mtu=1420&jc=6&jmin=10&jmax=50'
        '&s1=1&s2=2&s3=3&s4=4&h1=1-2&h2=3-4&h3=5-6&h4=7-8&i1=%3Cb+0x16%3E'
        '&publickey=xyzPUBLICKEY0123456789012345678901234=&'
        '#AWG';
    final p = UriParsers.parseShareLink(link, id: '1')!;
    expect(p.protocol, ProxyProtocol.awg);
    expect(p.server, 'host.example');
    expect(p.serverPort, 27718);
    final conf = '${p.outbound['awg_conf']}';
    expect(conf, contains('[Interface]'));
    expect(conf, contains('Jc = 6'));
    expect(conf, contains('I1 = <b 0x16>'));
    expect(conf, contains('Endpoint = host.example:27718'));
    expect(
      conf,
      contains('PublicKey = xyzPUBLICKEY0123456789012345678901234='),
    );
  });

  test('valid vpn:// blob still parses', () {
    final body = jsonEncode({
      'name': 'AWG test',
      'hostName': '203.0.113.10',
      'containers': [
        {
          'awg': {
            'last_config':
                '[Interface]\nPrivateKey = abc=\nJc = 4\n'
                '[Peer]\nPublicKey = xyz=\n'
                'Endpoint = 203.0.113.10:51820\n'
                'AllowedIPs = 0.0.0.0/0\n',
          },
        },
      ],
    });
    final blob = base64Url.encode(ZLibCodec().encode(utf8.encode(body)));
    final profiles = AwgSubscriptionParser.parse('vpn://$blob');
    expect(profiles, hasLength(1));
    expect(profiles.first.protocol, ProxyProtocol.awg);
    expect(profiles.first.server, '203.0.113.10');
  });

  test('broken vpn:// line is rejected without recursive parse', () {
    final sw = Stopwatch()..start();
    // Old code bounced SubscriptionParser.parse → AWG parser → parse forever
    // and allocated a decompression buffer at every level.
    expect(AwgSubscriptionParser.parse('vpn://AAAA'), isEmpty);
    expect(SubscriptionParser.parse('vpn://AAAA'), isEmpty);
    sw.stop();
    expect(sw.elapsed, lessThan(const Duration(seconds: 2)));
  });
}
