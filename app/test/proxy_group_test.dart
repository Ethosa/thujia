import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/features/subscription/subscription_parser.dart';
import 'package:vpn_mastery/models/proxy_group.dart';
import 'package:vpn_mastery/models/subscription.dart';
import 'package:vpn_mastery/services/proxy_groups.dart';

void main() {
  test('Clash proxy-groups keep types and nested members', () {
    const yaml = '''
proxies:
  - name: A
    type: vless
    server: a.example
    port: 443
    uuid: 11111111-1111-1111-1111-111111111111
    tls: true
  - name: B
    type: trojan
    server: b.example
    port: 443
    password: secret
    sni: b.example
proxy-groups:
  - name: Auto
    type: url-test
    url: https://www.gstatic.com/generate_204
    interval: 300
    tolerance: 50
    proxies: [A, B]
  - name: Balance
    type: load-balance
    proxies: [A, B]
  - name: Pick
    type: select
    proxies: [Auto, B]
''';
    final parsed = SubscriptionParser.parseDetailed(yaml);
    expect(parsed.profiles, hasLength(2));
    expect(parsed.groups, hasLength(3));

    final auto = parsed.groups.firstWhere((g) => g.name == 'Auto');
    expect(auto.type, ProxyGroupType.urlTest);
    expect(auto.members, ['A', 'B']);
    expect(auto.url, 'https://www.gstatic.com/generate_204');
    expect(auto.intervalSeconds, 300);
    expect(auto.toleranceMs, 50);

    final pick = parsed.groups.firstWhere((g) => g.name == 'Pick');
    expect(pick.type, ProxyGroupType.select);
    final resolved = resolveProxyGroupMembers(
      group: pick,
      allGroups: parsed.groups,
      profiles: parsed.profiles,
    );
    expect(resolved.map((p) => p.name), ['A', 'B']);
  });

  test('sing-box selector and urltest become groups', () {
    final json = jsonEncode({
      'outbounds': [
        {
          'type': 'vless',
          'tag': 'A',
          'server': 'a.example',
          'server_port': 443,
          'uuid': '11111111-1111-1111-1111-111111111111',
        },
        {
          'type': 'trojan',
          'tag': 'B',
          'server': 'b.example',
          'server_port': 443,
          'password': 'secret',
        },
        {
          'type': 'selector',
          'tag': 'Pick',
          'outbounds': ['A', 'B'],
          'default': 'B',
        },
        {
          'type': 'urltest',
          'tag': 'Auto',
          'outbounds': ['A', 'B'],
          'url': 'https://www.gstatic.com/generate_204',
          'interval': '5m',
        },
      ],
    });
    final parsed = SubscriptionParser.parseDetailed(json);
    expect(parsed.profiles, hasLength(2));
    expect(parsed.groups, hasLength(2));

    final pick = parsed.groups.firstWhere((g) => g.name == 'Pick');
    expect(pick.type, ProxyGroupType.select);
    expect(pick.selected, 'B');
    final auto = parsed.groups.firstWhere((g) => g.name == 'Auto');
    expect(auto.type, ProxyGroupType.urlTest);
    expect(auto.url, 'https://www.gstatic.com/generate_204');
  });

  test('Xray balancers become load-balance groups', () {
    final json = jsonEncode({
      'outbounds': [
        {
          'protocol': 'vless',
          'tag': 'A',
          'settings': {
            'vnext': [
              {
                'address': 'a.example',
                'port': 443,
                'users': [
                  {'id': '11111111-1111-1111-1111-111111111111'},
                ],
              },
            ],
          },
        },
      ],
      'routing': {
        'balancers': [
          {
            'tag': 'LB',
            'selector': ['A'],
            'strategy': {'type': 'roundRobin'},
          },
        ],
      },
    });
    final parsed = SubscriptionParser.parseDetailed(json);
    expect(parsed.profiles, hasLength(1));
    final lb = parsed.groups.single;
    expect(lb.name, 'LB');
    expect(lb.type, ProxyGroupType.loadBalance);
    expect(lb.members, ['A']);
  });

  test('base64-wrapped sing-box JSON keeps groups', () {
    final json = jsonEncode({
      'outbounds': [
        {
          'type': 'vless',
          'tag': 'A',
          'server': 'a.example',
          'server_port': 443,
          'uuid': '11111111-1111-1111-1111-111111111111',
        },
        {
          'type': 'selector',
          'tag': 'Pick',
          'outbounds': ['A'],
        },
      ],
    });
    final b64 = base64Encode(utf8.encode(json));
    final parsed = SubscriptionParser.parseDetailed(b64);
    expect(parsed.profiles, hasLength(1));
    expect(parsed.groups, hasLength(1));
    expect(parsed.groups.single.name, 'Pick');
  });

  test('subscription JSON round-trips groups and select choice', () {
    final sub = Subscription(
      id: 'sub-1',
      name: 'Panel',
      url: 'https://example.test/sub',
      profiles: const [],
      groups: [
        ProxyGroup(
          name: 'Pick',
          type: ProxyGroupType.select,
          members: const ['A', 'B'],
          selected: 'B',
        ),
      ],
    );
    final decoded = decodeSubscriptionsJson(jsonEncode([sub.toJson()])).single;
    expect(decoded.groups, hasLength(1));
    expect(decoded.groups.single.name, 'Pick');
    expect(decoded.groups.single.type, ProxyGroupType.select);
    expect(decoded.groups.single.selected, 'B');
  });

  test('profile-only parse API stays compatible', () {
    const yaml = '''
proxies:
  - name: A
    type: trojan
    server: a.example
    port: 443
    password: secret
    sni: a.example
proxy-groups:
  - name: Auto
    type: url-test
    proxies: [A]
''';
    final profiles = SubscriptionParser.parse(yaml);
    expect(profiles, hasLength(1));
    expect(profiles.single.name, 'A');
  });
}
