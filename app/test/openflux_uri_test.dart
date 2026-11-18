import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/features/subscription/openflux_uri.dart';
import 'package:vpn_mastery/features/subscription/subscription_parser.dart';
import 'package:vpn_mastery/features/vpn/core_router.dart';
import 'package:vpn_mastery/features/vpn/openflux_config.dart';
import 'package:vpn_mastery/features/vpn/xray_config.dart';
import 'package:vpn_mastery/models/profile.dart';

void main() {
  test('compressed and stored openflux links decode the direct dial', () {
    final payload = _payload();
    for (final link in [
      _link(payload, stored: false),
      _link(payload, stored: true),
      _link(payload, stored: true, standardAlphabet: true),
    ]) {
      final p = OpenfluxUri.parseShareLink('$link#Lab%20node', id: '1');
      expect(p, isNotNull);
      expect(p!.protocol, ProxyProtocol.openflux);
      expect(p.name, 'Lab node');
      expect(p.server, '1.2.3.4');
      expect(p.serverPort, 443);
      expect(p.outbound['secret'], '0123456789abcdef');
      expect(p.outbound['negotiate'], isTrue);
      expect(p.outbound['context'], 'http://openflux');
      expect(p.outbound['codec'], 'batched');
      expect(OpenfluxUri.directDial(p.outbound), '1.2.3.4:443');
      expect(p.securityLabel, 'DIRECT');
      expect(CoreRouter.resolve(p).core, VpnCoreId.openflux);
    }
  });

  test('highest-priority direct dial is the endpoint, including IPv6', () {
    final p = OpenfluxUri.parseShareLink(
      _link({
        'secret': '0123456789abcdef',
        'negotiate': true,
        'transports': [
          {'type': 'yandex', 'priority': 200, 'url': 'https://ya.ru'},
          {'type': 'direct', 'priority': 10, 'dial': '9.9.9.9:1'},
          {'type': 'direct', 'priority': 100, 'dial': '[2001:db8::1]:8443'},
        ],
      }),
      id: '1',
    );
    expect(p!.server, '2001:db8::1');
    expect(p.serverPort, 8443);
  });

  test('broken links are not imported', () {
    expect(
      OpenfluxUri.parseShareLink(
        _link(_payload(secret: 'short-secret')),
        id: '1',
      ),
      isNull,
    );
    expect(
      OpenfluxUri.parseShareLink(
        _link(_payload()..['negotiate'] = false),
        id: '1',
      ),
      isNull,
    );
    expect(
      OpenfluxUri.parseShareLink(
        _link(_payload()..['mode'] = 'stream'),
        id: '1',
      ),
      isNull,
    );
    expect(
      OpenfluxUri.parseShareLink(
        _link({
          'secret': '0123456789abcdef',
          'negotiate': true,
          'transports': [
            {'type': 'yandex', 'priority': 10, 'url': 'https://ya.ru'},
          ],
        }),
        id: '1',
      ),
      isNull,
    );
    expect(
      OpenfluxUri.parseShareLink(
        _link({
          'secret': '0123456789abcdef',
          'negotiate': true,
          'transports': [
            {'type': 'direct', 'priority': 100},
          ],
        }),
        id: '1',
      ),
      isNull,
    );
  });

  test('client conf forces negotiate and keeps the secret out of the file', () {
    final p = OpenfluxUri.parseShareLink(_link(_payload()), id: '1')!;
    final json = OpenfluxConfigBuilder.build(p);
    expect(OpenfluxConfigBuilder.redact(json), isNot(contains('0123456789abcdef')));
    expect(OpenfluxConfigBuilder.redact(json), contains('"secret":"***"'));
    final conf = OpenfluxConfigBuilder.renderConf(
      configJson: json,
      secretPath: r'C:\keys\secret.txt',
      socksListenPort: OpenfluxConfigBuilder.socksPort,
    );
    expect(conf, contains('Role = client'));
    expect(conf, contains(r'EncryptionKeyFile = C:\keys\secret.txt'));
    expect(conf, contains('[Transport "direct"]'));
    expect(conf, contains('Dial = 1.2.3.4:443'));
    expect(conf, isNot(contains('0123456789abcdef')));
    final args = OpenfluxConfigBuilder.cliArgs(
      confPath: 'client.conf',
      secretPath: 'secret.txt',
      context: 'http://openflux',
      socksListenPort: 10816,
      codec: 'batched',
    );
    expect(args, contains('--negotiate'));
    expect(args, contains('--session-context'));
    expect(args, contains('http://openflux'));
  });

  test('Xray copies object-form finalmask from a JSON subscription', () {
    const mask = {
      'udp': [
        {
          'type': 'xdns',
          'settings': {
            'domains': [
              {'name': 'example.com'},
            ],
          },
        },
      ],
    };
    final profiles = SubscriptionParser.parse(
      jsonEncode([
        {
          'protocol': 'vless',
          'tag': 'xdns',
          'settings': {
            'vnext': [
              {
                'address': '1.2.3.4',
                'port': 443,
                'users': [
                  {'id': '11111111-1111-1111-1111-111111111111'},
                ],
              },
            ],
          },
          'streamSettings': {
            'network': 'tcp',
            'security': 'tls',
            'tlsSettings': {'serverName': 'example.com'},
            'finalmask': mask,
          },
        },
      ]),
    );
    expect(profiles, hasLength(1));
    expect(profiles.single.outbound['finalmask'], mask);
    final built = jsonDecode(XrayConfigBuilder.build(profiles.single));
    final outbounds = built['outbounds'] as List;
    final proxy = outbounds.cast<Map>().firstWhere(
      (o) => o['protocol'] == 'vless',
    );
    expect(proxy['streamSettings']['finalmask'], mask);
  });
}

Map<String, dynamic> _payload({String secret = '0123456789abcdef'}) => {
  'name': 'lab',
  'negotiate': true,
  'codec': 'batched',
  'secret': secret,
  'context': 'http://openflux',
  'transports': [
    {
      'type': 'direct',
      'name': 'direct',
      'priority': 100,
      'dial': '1.2.3.4:443',
    },
    {'type': 'yandex', 'priority': 10, 'url': 'https://ya.ru'},
  ],
};

String _link(
  Map<String, dynamic> payload, {
  bool stored = false,
  bool standardAlphabet = false,
}) {
  final raw = utf8.encode(jsonEncode(payload));
  final packed = stored
      ? _storedDeflate(raw)
      : ZLibEncoder(raw: true).convert(raw);
  final body = standardAlphabet
      ? base64.encode(packed).replaceAll('=', '')
      : base64Url.encode(packed).replaceAll('=', '');
  return '${OpenfluxUri.prefix}$body';
}

/// Raw DEFLATE stored block, matching the lucx panel encoder.
Uint8List _storedDeflate(List<int> data) {
  final out = BytesBuilder();
  var offset = 0;
  do {
    final end = (offset + 65535).clamp(0, data.length);
    final chunk = data.sublist(offset, end);
    final last = end == data.length;
    out.addByte(last ? 0x01 : 0x00);
    final len = chunk.length;
    out
      ..addByte(len & 0xff)
      ..addByte((len >> 8) & 0xff);
    final nlen = len ^ 0xffff;
    out
      ..addByte(nlen & 0xff)
      ..addByte((nlen >> 8) & 0xff)
      ..add(chunk);
    offset = end;
  } while (offset < data.length);
  return out.toBytes();
}
