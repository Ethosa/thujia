import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/features/vpn/core_router.dart';
import 'package:vpn_mastery/features/vpn/xray_config.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/tun_tech_options.dart';

Profile _profile(
  ProxyProtocol protocol, {
  Map<String, dynamic>? outbound,
}) =>
    Profile(
      id: '1',
      name: 'test',
      protocol: protocol,
      server: 'example.com',
      serverPort: 443,
      outbound: outbound ??
          {
            'type': protocol.name,
            'server': 'example.com',
            'server_port': 443,
            'uuid': '11111111-1111-1111-1111-111111111111',
            'password': 'secret',
            'method': 'aes-128-gcm',
            'tls': {'enabled': true, 'server_name': 'example.com'},
          },
    );

void main() {
  test('auto prefers xray for vless', () {
    final r = CoreRouter.resolve(_profile(ProxyProtocol.vless));
    expect(r.isOk, isTrue);
    expect(r.core, VpnCoreId.xray);
  });

  test('auto prefers xray for trojan and vmess', () {
    expect(
      CoreRouter.resolve(_profile(ProxyProtocol.trojan)).core,
      VpnCoreId.xray,
    );
    expect(
      CoreRouter.resolve(_profile(ProxyProtocol.vmess)).core,
      VpnCoreId.xray,
    );
  });

  test('auto prefers xray for xhttp transport', () {
    final r = CoreRouter.resolve(
      _profile(
        ProxyProtocol.vless,
        outbound: {
          'type': 'vless',
          'server': 'example.com',
          'server_port': 443,
          'uuid': '11111111-1111-1111-1111-111111111111',
          'tls': {'enabled': true, 'server_name': 'example.com'},
          'transport': {'type': 'xhttp', 'path': '/'},
        },
      ),
    );
    expect(r.isOk, isTrue);
    expect(r.core, VpnCoreId.xray);
  });

  test('auto prefers xray for shadowsocks', () {
    expect(
      CoreRouter.resolve(_profile(ProxyProtocol.shadowsocks)).core,
      VpnCoreId.xray,
    );
  });

  test('alternateCore swaps xray and singbox for vless', () {
    final p = _profile(ProxyProtocol.vless);
    expect(CoreRouter.alternateCore(p, VpnCoreId.xray), VpnCoreId.singbox);
    expect(CoreRouter.alternateCore(p, VpnCoreId.singbox), VpnCoreId.xray);
    expect(
      CoreRouter.preferenceForCore(VpnCoreId.singbox),
      VpnCorePreference.singbox,
    );
  });

  test('alternateCore is null for hysteria2 and sidecars', () {
    expect(
      CoreRouter.alternateCore(
        _profile(ProxyProtocol.hysteria2),
        VpnCoreId.singbox,
      ),
      isNull,
    );
    expect(
      CoreRouter.alternateCore(
        _profile(
          ProxyProtocol.awg,
          outbound: {
            'type': 'awg',
            'awg_conf':
                '[Interface]\nPrivateKey=x\n[Peer]\nPublicKey=y\nEndpoint=1.2.3.4:51820',
          },
        ),
        VpnCoreId.amneziaWg,
      ),
      isNull,
    );
  });

  test('auto keeps naive and hysteria2 on singbox', () {
    expect(
      CoreRouter.resolve(_profile(ProxyProtocol.naive)).core,
      VpnCoreId.singbox,
    );
    expect(
      CoreRouter.resolve(_profile(ProxyProtocol.hysteria2)).core,
      VpnCoreId.singbox,
    );
  });

  test('auto keeps anytls and tuic on singbox', () {
    expect(
      CoreRouter.resolve(_profile(ProxyProtocol.anytls)).core,
      VpnCoreId.singbox,
    );
    expect(
      CoreRouter.resolve(_profile(ProxyProtocol.tuic)).core,
      VpnCoreId.singbox,
    );
    expect(
      CoreRouter.alternateCore(
        _profile(ProxyProtocol.anytls),
        VpnCoreId.singbox,
      ),
      isNull,
    );
  });

  test('auto resolves trusttunnel to embedded sing-box on mobile', () {
    final tt = _profile(
      ProxyProtocol.trusttunnel,
      outbound: {
        'type': 'trusttunnel',
        'hostname': 'vpn.example.com',
        'addresses': ['1.2.3.4:443'],
        'username': 'u',
        'password': 'p',
        'upstream_protocol': 'http2',
      },
    );
    final r = CoreRouter.resolve(tt);
    expect(r.isOk, isTrue);
    expect(r.core, VpnCoreId.singbox);
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      expect(CoreRouter.resolve(tt).core, VpnCoreId.trusttunnel);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  test('singbox preference uses embedded trusttunnel on mobile', () {
    final tt = _profile(
      ProxyProtocol.trusttunnel,
      outbound: {
        'type': 'trusttunnel',
        'hostname': 'vpn.example.com',
        'addresses': ['1.2.3.4:443'],
        'username': 'u',
        'password': 'p',
      },
    );
    final r = CoreRouter.resolve(
      tt,
      preference: VpnCorePreference.singbox,
    );
    expect(r.core, VpnCoreId.singbox);
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      expect(
        CoreRouter.resolve(tt, preference: VpnCorePreference.singbox).core,
        VpnCoreId.trusttunnel,
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  test('auto resolves olcrtc for valid share fields', () {
    final r = CoreRouter.resolve(
      _profile(
        ProxyProtocol.olcrtc,
        outbound: {
          'type': 'olcrtc',
          'provider': 'jitsi',
          'transport': 'datachannel',
          'room': 'https://meet.example.org/myroom',
          'key': 'd823fa01cb3e0609b67322f7cf984c4ee2e4ce2e294936fc24ef38c9e59f4799',
        },
      ),
    );
    expect(r.isOk, isTrue);
    expect(r.core, VpnCoreId.olcrtc);
  });

  test('auto fails for olcrtc without a 32-byte key', () {
    final r = CoreRouter.resolve(_profile(ProxyProtocol.olcrtc));
    expect(r.isOk, isFalse);
    expect(r.errorKey, 'coreNotReady');
  });

  test('auto resolves singbox for awg on mobile', () {
    final r = CoreRouter.resolve(
      _profile(
        ProxyProtocol.awg,
        outbound: {
          'type': 'awg',
          'awg_conf': '[Interface]\nPrivateKey=x\n[Peer]\nPublicKey=y\nEndpoint=1.2.3.4:51820',
        },
      ),
    );
    expect(r.isOk, isTrue);
    expect(r.core, VpnCoreId.singbox);
  });

  test('singbox preference still uses olcrtc engine', () {
    final r = CoreRouter.resolve(
      _profile(
        ProxyProtocol.olcrtc,
        outbound: {
          'type': 'olcrtc',
          'provider': 'jitsi',
          'transport': 'datachannel',
          'room': 'https://meet.example.org/myroom',
          'key': 'd823fa01cb3e0609b67322f7cf984c4ee2e4ce2e294936fc24ef38c9e59f4799',
        },
      ),
      preference: VpnCorePreference.singbox,
    );
    expect(r.core, VpnCoreId.olcrtc);
  });

  test('singbox preference keeps vless on singbox', () {
    final r = CoreRouter.resolve(
      _profile(ProxyProtocol.vless),
      preference: VpnCorePreference.singbox,
    );
    expect(r.isOk, isTrue);
    expect(r.core, VpnCoreId.singbox);
  });

  test('xray preference accepts vless', () {
    final r = CoreRouter.resolve(
      _profile(ProxyProtocol.vless),
      preference: VpnCorePreference.xray,
    );
    expect(r.isOk, isTrue);
    expect(r.core, VpnCoreId.xray);
  });

  test('xray preference rejects hysteria2', () {
    final r = CoreRouter.resolve(
      _profile(ProxyProtocol.hysteria2),
      preference: VpnCorePreference.xray,
    );
    expect(r.isOk, isFalse);
    expect(r.errorKey, 'coreProtocolMismatch');
  });

  test('mihomo preference accepts vless and hysteria2', () {
    expect(
      CoreRouter.resolve(
        _profile(ProxyProtocol.vless),
        preference: VpnCorePreference.mihomo,
      ).core,
      VpnCoreId.mihomo,
    );
    expect(
      CoreRouter.resolve(
        _profile(ProxyProtocol.hysteria2),
        preference: VpnCorePreference.mihomo,
      ).core,
      VpnCoreId.mihomo,
    );
  });

  test('mihomo preference rejects naive', () {
    final r = CoreRouter.resolve(
      _profile(ProxyProtocol.naive),
      preference: VpnCorePreference.mihomo,
    );
    expect(r.isOk, isFalse);
    expect(r.errorKey, 'coreProtocolMismatch');
  });

  test('mihomo preference uses embedded trusttunnel on mobile', () {
    final tt = _profile(
      ProxyProtocol.trusttunnel,
      outbound: {
        'type': 'trusttunnel',
        'hostname': 'vpn.example.com',
        'addresses': ['1.2.3.4:443'],
        'username': 'u',
        'password': 'p',
      },
    );
    final r = CoreRouter.resolve(
      tt,
      preference: VpnCorePreference.mihomo,
    );
    expect(r.core, VpnCoreId.singbox);
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      expect(
        CoreRouter.resolve(tt, preference: VpnCorePreference.mihomo).core,
        VpnCoreId.trusttunnel,
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  test('auto does not pick mihomo', () {
    expect(
      CoreRouter.resolve(_profile(ProxyProtocol.vless)).core,
      isNot(VpnCoreId.mihomo),
    );
    expect(
      CoreRouter.preferenceForCore(VpnCoreId.mihomo),
      VpnCorePreference.mihomo,
    );
  });

  test('xray config builds socks inbound not tun', () {
    final json = XrayConfigBuilder.build(
      _profile(
        ProxyProtocol.trojan,
        outbound: {
          'type': 'trojan',
          'server': 'example.com',
          'server_port': 443,
          'password': 'x',
          'tls': {'enabled': true, 'server_name': 'example.com'},
        },
      ),
    );
    expect(json, contains('"protocol":"trojan"'));
    expect(json, contains('"protocol":"socks"'));
    expect(json, contains('"listen":"127.0.0.1"'));
    expect(json, contains('"port":10808'));
    expect(json, isNot(contains('"protocol":"tun"')));
    expect(json, isNot(contains('"xray.tun.fd"')));
  });

  test('xray mux when enabled in tech options', () {
    final json = XrayConfigBuilder.build(
      _profile(ProxyProtocol.vless),
      tech: const TunTechOptions(useMux: true),
    );
    expect(json, contains('"mux"'));
    expect(json, contains('"enabled":true'));
  });

  test('auto keeps wireguard on singbox', () {
    expect(
      CoreRouter.resolve(_profile(ProxyProtocol.wireguard)).core,
      VpnCoreId.singbox,
    );
  });

  test('mieru routes to embedded sing-box on mobile; qwdtt to sidecar; panel inbound stays blocked', () {
    final mieru = _profile(
      ProxyProtocol.mieru,
      outbound: {
        'username': 'alice',
        'password': 'secret',
        'server': 'example.com',
      },
    );
    expect(CoreRouter.resolve(mieru).core, VpnCoreId.singbox);
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      expect(CoreRouter.resolve(mieru).core, VpnCoreId.mieru);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
    expect(
      CoreRouter.resolve(
        _profile(
          ProxyProtocol.qwdtt,
          outbound: {
            'peer': '1.2.3.4:56000',
            'hashes': 'vkhash',
            'password': 'pw',
          },
        ),
      ).core,
      VpnCoreId.qwdtt,
    );
    expect(
      CoreRouter.resolve(
        _profile(
          ProxyProtocol.csqtt,
          outbound: {
            'peer': '1.2.3.4:46000',
            'hashes': 'vkhashvalue123456',
            'password': 'pw',
          },
        ),
      ).core,
      VpnCoreId.csqtt,
    );
    expect(
      CoreRouter.resolve(
        _profile(
          ProxyProtocol.openflux,
          outbound: {
            'type': 'openflux',
            'secret': '0123456789abcdef',
            'negotiate': true,
            'transports': [
              {'type': 'direct', 'priority': 100, 'dial': '1.2.3.4:443'},
            ],
          },
        ),
      ).core,
      VpnCoreId.openflux,
    );
    expect(
      CoreRouter.resolve(_profile(ProxyProtocol.openflux)).errorKey,
      'coreNotReady',
    );
    expect(
      CoreRouter.resolve(_profile(ProxyProtocol.panelInbound)).errorKey,
      'panelInboundNotClient',
    );
  });

  test('desktop auto uses xray and sidecar cores', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    expect(
      CoreRouter.resolve(_profile(ProxyProtocol.vless)).core,
      VpnCoreId.xray,
    );
    expect(
      CoreRouter.resolve(_profile(ProxyProtocol.hysteria2)).core,
      VpnCoreId.singbox,
    );
    expect(VpnCoreId.xray.isAvailable, isTrue);
    expect(VpnCoreId.amneziaWg.isAvailable, isTrue);
    expect(VpnCoreId.mieru.isAvailable, isTrue);
    expect(VpnCoreId.qwdtt.isAvailable, isTrue);
    expect(VpnCoreId.csqtt.isAvailable, isTrue);
    expect(VpnCoreId.openflux.isAvailable, isTrue);
    expect(
      CoreRouter.resolve(
        _profile(
          ProxyProtocol.awg,
          outbound: {
            'type': 'awg',
            'awg_conf':
                '[Interface]\nPrivateKey=x\n[Peer]\nPublicKey=y\nEndpoint=1.2.3.4:51820',
          },
        ),
      ).core,
      VpnCoreId.amneziaWg,
    );
    expect(
      CoreRouter.resolve(
        _profile(
          ProxyProtocol.mieru,
          outbound: {
            'username': 'alice',
            'password': 'secret',
            'server': 'example.com',
          },
        ),
      ).core,
      VpnCoreId.mieru,
    );
    expect(
      CoreRouter.resolve(
        _profile(
          ProxyProtocol.qwdtt,
          outbound: {
            'peer': '1.2.3.4:56000',
            'hashes': 'vkhash',
            'password': 'pw',
          },
        ),
      ).core,
      VpnCoreId.qwdtt,
    );
    expect(
      CoreRouter.resolve(
        _profile(
          ProxyProtocol.csqtt,
          outbound: {
            'peer': '1.2.3.4:46000',
            'hashes': 'vkhashvalue123456',
            'password': 'pw',
          },
        ),
      ).core,
      VpnCoreId.csqtt,
    );
  });
}
