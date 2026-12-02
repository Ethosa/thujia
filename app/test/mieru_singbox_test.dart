import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/features/subscription/uri_parsers.dart';
import 'package:vpn_mastery/features/vpn/core_router.dart';
import 'package:vpn_mastery/features/vpn/singbox_config.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/ping_service.dart';

const _uri =
    'mierus://alice:s3cret@m.example?port=20100&port=20101&protocol=TCP'
    '&mtu=1400&multiplexing=MULTIPLEXING_LOW#mieru-test';

Profile _profile() {
  final profile = UriParsers.parseShareLink(_uri, id: 'm1');
  expect(profile, isNotNull);
  return profile!;
}

void main() {
  test('mieru profile becomes a native sing-box-extended outbound', () {
    final profile = _profile();
    final outbound = SingboxConfigBuilder.prepareOutbound(
      profile,
      tag: 'proxy-mieru',
    );

    expect(outbound['type'], 'mieru');
    expect(outbound['tag'], 'proxy-mieru');
    expect(outbound['server'], 'm.example');
    expect(outbound['server_port'], 20100);
    expect(outbound['username'], 'alice');
    expect(outbound['password'], 's3cret');
    expect(outbound['transport'], 'TCP');
    expect(outbound['server_ports'], ['20101-20101']);
    expect(outbound['multiplexing'], 'MULTIPLEXING_LOW');
    expect(outbound.containsKey('profile_json'), isFalse);
  });

  test('mieru sing-box config resolves DNS over TCP only', () {
    final profile = _profile();
    final decoded =
        jsonDecode(
              SingboxConfigBuilder.build(profile, tag: 'proxy-mieru'),
            )
            as Map<String, dynamic>;

    final dns = decoded['dns'] as Map;
    final remote = (dns['servers'] as List)
        .cast<Map>()
        .firstWhere((s) => s['tag'] == 'remote');
    expect(remote['type'], 'tcp');

    final outbound = (decoded['outbounds'] as List)
        .cast<Map>()
        .firstWhere((o) => o['tag'] == 'proxy-mieru');
    expect(outbound['type'], 'mieru');
    expect(SingboxConfigBuilder.supportsUdpRelay(profile), isFalse);
  });

  test('mieru routes to a core', () {
    final result = CoreRouter.resolve(_profile());
    expect(result.errorKey, isNull);
    expect(result.core, isNotNull);
  });

  test('only the mieru sidecar uses the SOCKS probe path', () {
    final profile = _profile();
    expect(
      PingService.isSocksSidecarProbe(profile, core: VpnCoreId.singbox),
      isFalse,
    );
    expect(
      PingService.isSocksSidecarProbe(profile, core: VpnCoreId.mieru),
      isTrue,
    );
  });
}