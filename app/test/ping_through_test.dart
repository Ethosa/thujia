import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/features/vpn/core_router.dart';
import 'package:vpn_mastery/services/ping_service.dart';

Profile _profile(ProxyProtocol proto, {Map<String, dynamic>? outbound}) =>
    Profile(
      id: proto.name,
      name: proto.name,
      protocol: proto,
      server: 'host.example',
      serverPort: 443,
      outbound:
          outbound ??
          {
            'type': proto.name,
            'server': 'host.example',
            'server_port': 443,
            // Xray 26 refuses plaintext VLESS/Trojan to public hosts.
            'tls': {'enabled': true, 'server_name': 'host.example'},
          },
    );

void main() {
  test('olcrtc and sidecars use through-probe not tcp fallback', () {
    final p = _profile(ProxyProtocol.olcrtc);
    expect(PingService.canProbeThrough(p), isTrue);
    expect(PingService.isSocksSidecarProbe(p), isTrue);
    expect(PingService.canProbeThrough(_profile(ProxyProtocol.vless)), isTrue);
    expect(
      PingService.isSocksSidecarProbe(_profile(ProxyProtocol.vless)),
      isFalse,
    );
  });

  test('trusttunnel and mieru are SOCKS only on their desktop sidecars', () {
    expect(
      PingService.isSocksSidecarProbe(_profile(ProxyProtocol.trusttunnel)),
      isFalse,
    );
    expect(
      PingService.isSocksSidecarProbe(
        _profile(ProxyProtocol.trusttunnel),
        core: VpnCoreId.trusttunnel,
      ),
      isTrue,
    );
    expect(
      PingService.isSocksSidecarProbe(_profile(ProxyProtocol.mieru)),
      isFalse,
    );
    expect(
      PingService.isSocksSidecarProbe(
        _profile(ProxyProtocol.mieru),
        core: VpnCoreId.mieru,
      ),
      isTrue,
    );
  });

  test('mihomo preference probes through SOCKS sidecar', () {
    final p = _profile(ProxyProtocol.vless);
    expect(PingService.isSocksSidecarProbe(p, core: VpnCoreId.mihomo), isTrue);
    expect(PingService.canProbeThrough(p, core: VpnCoreId.mihomo), isTrue);
  });

  test('through mode never prefers host icmp for olcrtc awg qwdtt', () {
    expect(
      PingService.isSocksSidecarProbe(_profile(ProxyProtocol.olcrtc)),
      isTrue,
    );
    expect(PingService.canProbeThrough(_profile(ProxyProtocol.olcrtc)), isTrue);
    expect(
      PingService.isSocksSidecarProbe(_profile(ProxyProtocol.qwdtt)),
      isTrue,
    );
    expect(PingService.canProbeThrough(_profile(ProxyProtocol.qwdtt)), isTrue);
    expect(
      PingService.isSocksSidecarProbe(_profile(ProxyProtocol.csqtt)),
      isTrue,
    );
    expect(PingService.canProbeThrough(_profile(ProxyProtocol.csqtt)), isTrue);
    expect(PingService.isAmneziaWg(_profile(ProxyProtocol.awg)), isTrue);
    expect(PingService.isWireGuardThrough(_profile(ProxyProtocol.awg)), isTrue);
    expect(
      PingService.isSocksSidecarProbe(_profile(ProxyProtocol.vless)),
      isFalse,
    );
    expect(
      PingService.isSocksSidecarProbe(_profile(ProxyProtocol.mieru)),
      isFalse,
    );
  });

  test('sanitizeThroughPingMs drops fake local readings', () {
    expect(sanitizeThroughPingMs(null), isNull);
    expect(sanitizeThroughPingMs(0), isNull);
    expect(sanitizeThroughPingMs(1), isNull);
    expect(sanitizeThroughPingMs(4), isNull);
    expect(sanitizeThroughPingMs(5), 5);
    expect(sanitizeThroughPingMs(24), 24);
    expect(sanitizeThroughPingMs(25), 25);
    expect(sanitizeThroughPingMs(284), 284);
  });

  test('ping cache round-trips null timeouts', () {
    final src = {'alive': 88, 'dead': null};
    final raw = encodePingMsCache(src);
    expect(decodePingMsCache(raw), src);
    expect(decodePingMsCache(null), isEmpty);
    expect(decodePingMsCache('nope'), isEmpty);
  });

  test('explicit ping uses a burst; background stays light', () {
    expect(kPingThroughWorkersInteractive, 32);
    expect(kPingThroughWorkersBackground, inInclusiveRange(1, 3));
    expect(
      kPingSocksWorkersInteractive,
      lessThanOrEqualTo(kPingThroughWorkersInteractive),
    );
    expect(kPingTcpWorkersBackground, kPingThroughWorkersBackground);
    expect(kPingThroughParallelChunksInteractive, 2);
    expect(kPingThroughParallelChunksBackground, 1);
    expect(
      kPingThroughChunkPortStride,
      greaterThan(kPingThroughWorkersInteractive),
    );
    // Phones keep one probe core and a bounded HTTP window so a full-list
    // ping cannot pin every CPU core.
    expect(throughParallelChunks(interactive: true, desktop: false), 1);
    expect(throughBatchHttpConcurrency(desktop: false), lessThanOrEqualTo(32));
  });

  test('route epoch change does not accept a probe result', () {
    expect(
      pingResultIsCurrent(
        gen: 1,
        currentGen: 1,
        epoch: 3,
        currentEpoch: 3,
        routeHeld: false,
      ),
      isTrue,
    );
    expect(
      pingResultIsCurrent(
        gen: 1,
        currentGen: 1,
        epoch: 3,
        currentEpoch: 4,
        routeHeld: false,
      ),
      isFalse,
    );
    expect(
      pingResultIsCurrent(
        gen: 1,
        currentGen: 2,
        epoch: 3,
        currentEpoch: 3,
        routeHeld: false,
      ),
      isFalse,
    );
    expect(
      pingResultIsCurrent(
        gen: 1,
        currentGen: 1,
        epoch: 3,
        currentEpoch: 3,
        routeHeld: true,
      ),
      isFalse,
    );
  });

  test('android host-endpoint through covers awg, not embedded trusttunnel', () {
    expect(
      PingService.usesHostEndpointThrough(
        _profile(ProxyProtocol.awg),
        desktop: false,
      ),
      isTrue,
    );
    expect(
      PingService.usesHostEndpointThrough(
        _profile(ProxyProtocol.awg),
        desktop: true,
      ),
      isFalse,
    );
    expect(
      PingService.usesHostEndpointThrough(
        _profile(ProxyProtocol.trusttunnel),
        desktop: false,
      ),
      isFalse,
    );
    expect(
      PingService.usesHostEndpointThrough(
        _profile(ProxyProtocol.trusttunnel),
        desktop: true,
      ),
      isFalse,
    );
  });

  test('wireguard uses through probe bucket not icmp-only udp', () {
    final wg = _profile(ProxyProtocol.wireguard);
    expect(PingService.isWireGuardThrough(wg), isTrue);
    expect(PingService.isUdpTunnel(wg), isFalse);
    expect(PingService.isAmneziaWg(wg), isFalse);
  });

  test('through grouping buckets xray singbox socks sidecars and awg', () {
    final profiles = [
      _profile(ProxyProtocol.vless),
      _profile(
        ProxyProtocol.vmess,
        outbound: {
          'type': 'vmess',
          'server': 'host.example',
          'server_port': 443,
          'uuid': '11111111-1111-1111-1111-111111111111',
        },
      ),
      _profile(ProxyProtocol.hysteria2),
      _profile(
        ProxyProtocol.mieru,
        outbound: {'username': 'u', 'password': 'p', 'server': 'host.example'},
      ),
      _profile(
        ProxyProtocol.trusttunnel,
        outbound: {
          'hostname': 'host.example',
          'addresses': ['host.example:443'],
          'username': 'u',
          'password': 'p',
        },
      ),
      _profile(
        ProxyProtocol.olcrtc,
        outbound: {
          'provider': 'jitsi',
          'transport': 'datachannel',
          'room': 'meet.jit.si/room',
          'key':
              '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
        },
      ),
      _profile(
        ProxyProtocol.qwdtt,
        outbound: {
          'peer': 'host.example:443',
          'hashes': 'abc',
          'password': 'p',
        },
      ),
      _profile(
        ProxyProtocol.csqtt,
        outbound: {
          'peer': 'host.example:46000',
          'hashes': 'vkhashvalue123456',
          'password': 'p',
        },
      ),
      _profile(
        ProxyProtocol.openflux,
        outbound: {
          'type': 'openflux',
          'secret': '0123456789abcdef',
          'negotiate': true,
          'transports': [
            {'type': 'direct', 'priority': 100, 'dial': 'host.example:443'},
          ],
        },
      ),
      _profile(
        ProxyProtocol.wireguard,
        outbound: {
          'type': 'wireguard',
          'server': 'host.example',
          'server_port': 51820,
          'private_key': 'priv',
          'peer_public_key': 'pub',
          'local_address': '10.0.0.2/32',
        },
      ),
      _profile(ProxyProtocol.awg),
    ];

    final android = PingService.groupThroughTargets(
      batch: profiles,
      desktop: false,
    );
    expect(android.xray.map((e) => e.protocol).toSet(), {
      ProxyProtocol.vless,
      ProxyProtocol.vmess,
    });
    expect(android.box.map((e) => e.protocol).toList(), [
      ProxyProtocol.hysteria2,
      ProxyProtocol.mieru,
      ProxyProtocol.trusttunnel,
    ]);
    expect(android.socks.map((e) => e.protocol).toSet(), {
      ProxyProtocol.olcrtc,
      ProxyProtocol.qwdtt,
      ProxyProtocol.csqtt,
      ProxyProtocol.openflux,
    });
    expect(android.wireguard.single.protocol, ProxyProtocol.wireguard);
    expect(android.awgNative, isEmpty);
    expect(android.hostPing.map((e) => e.protocol).toSet(), {
      ProxyProtocol.awg,
    });

    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    late final ThroughPingGroups desktop;
    try {
      desktop = PingService.groupThroughTargets(
        batch: profiles,
        desktop: true,
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
    expect(desktop.awgNative.single.protocol, ProxyProtocol.awg);
    expect(
      desktop.socks.map((e) => e.protocol).toSet(),
      contains(ProxyProtocol.trusttunnel),
    );
    expect(
      desktop.hostPing.map((e) => e.protocol),
      isNot(contains(ProxyProtocol.awg)),
    );
  });

  test('selectTargets onlyMissing keeps timeout cache and fills gaps', () {
    final cached = _profile(ProxyProtocol.vless);
    final timedOut = _profile(ProxyProtocol.vmess);
    final missing = _profile(ProxyProtocol.trojan);
    final pings = <String, int?>{cached.id: 42, timedOut.id: null};
    final all = [cached, timedOut, missing];
    expect(
      PingService.selectTargets(profiles: all, pings: pings).map((e) => e.id),
      [cached.id, timedOut.id, missing.id],
    );
    expect(
      PingService.selectTargets(
        profiles: all,
        pings: pings,
        onlyMissing: true,
      ).map((e) => e.id),
      [missing.id],
    );
  });

  test('mieru probes through sing-box on mobile and SOCKS on its sidecar', () {
    final p = _profile(
      ProxyProtocol.mieru,
      outbound: {'username': 'u', 'password': 'p', 'server': 'host.example'},
    );
    expect(PingService.isSocksSidecarProbe(p), isFalse);
    expect(CoreRouter.resolve(p).core, VpnCoreId.singbox);
    expect(PingService.isSocksSidecarProbe(p, core: VpnCoreId.mieru), isTrue);
  });
}
