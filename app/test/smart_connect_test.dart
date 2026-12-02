import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/features/vpn/core_router.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/services/smart_connect/smart_connect.dart';

Profile _p(
  String id, {
  ProxyProtocol protocol = ProxyProtocol.vless,
  String server = 'a.example.com',
  int port = 443,
  String name = 'Node',
  Map<String, dynamic>? outbound,
  String? transport,
  bool reality = false,
  bool quic = false,
}) {
  final ob = <String, dynamic>{
    'type': protocol.name,
    if (transport != null) 'transport': {'type': transport},
    if (quic) 'quic': true,
    if (reality)
      'tls': {
        'enabled': true,
        'reality': {'enabled': true, 'public_key': 'x'},
      }
    else
      // Xray 26 refuses plaintext VLESS/Trojan to public hosts.
      'tls': {'enabled': true, 'server_name': server},
    ...?outbound,
  };
  return Profile(
    id: id,
    name: name,
    protocol: protocol,
    server: server,
    serverPort: port,
    outbound: ob,
  );
}

void main() {
  group('smart preferences', () {
    final ru = _p('ru', name: '🇷🇺 Russia');
    final nl = _p(
      'nl',
      name: '🇳🇱 Netherlands',
      protocol: ProxyProtocol.openflux,
    );
    final unknown = _p('unknown');

    test('country rules include every fallback consistently', () {
      expect(smartCountryAllows(ru, SmartCountryMode.exclude, {'RU'}), isFalse);
      expect(smartCountryAllows(nl, SmartCountryMode.exclude, {'RU'}), isTrue);
      expect(
        smartCountryAllows(unknown, SmartCountryMode.only, {'NL'}),
        isFalse,
      );
      expect(smartCountryAllows(nl, SmartCountryMode.only, {'NL'}), isTrue);
      expect(smartCountryAllows(ru, null, {}), isFalse);
      final eligible = [ru, nl, unknown]
          .where((p) => smartCountryAllows(p, SmartCountryMode.exclude, {'RU'}))
          .toList();
      final ranked = rankCandidates(
        profiles: eligible,
        samples: {
          for (final p in eligible) p.id: const PathSample(meanMs: 50, loss: 0),
        },
        net: const NetworkCondition(),
      );
      final attempts = buildSmartAttempts(ranked: ranked, eligible: eligible);
      expect(attempts.any((a) => a.profile.id == ru.id), isFalse);
    });

    test('zero latency is not a working path', () {
      expect(pathSampleFromRtts([0, 0]).alive, isFalse);
      expect(const PathSample(meanMs: 0).alive, isFalse);
    });

    test('priority counter gives transparent weighted points', () {
      final points = smartPriorityFor(
        profile: nl,
        sample: const PathSample(meanMs: 90, loss: 0),
        countryMode: SmartCountryMode.prefer,
        selectedCountries: {'NL'},
        favoriteCountry: 'NL',
        preferredProtocol: ProxyProtocol.openflux,
        successes: 2,
      );
      expect(points.modern, 2);
      expect(points.latency, 5);
      expect(points.allowedCountry, 1);
      expect(points.favoriteCountry, 3);
      expect(points.preferredProtocol, 4);
      expect(points.reliability, 4);
      expect(points.total, 19);
      expect(points.protocolPoints, 6);
      expect(points.countryPoints, 4);
      expect(points.explain(russian: true), contains('19/21'));
      expect(
        points.explain(russian: true),
        '19/21 · пинг +5 · протокол +6 · страна +4 · история +4',
      );
    });

    test('history fades so a recovered node can climb back', () {
      final start = DateTime(2026, 1, 1);
      final half = decaySmartHistory(
        successes: 10,
        failures: 4,
        updatedAt: start,
        now: start.add(const Duration(days: 14)),
      );
      expect(half.successes, 5);
      expect(half.failures, 2);

      final old = decaySmartHistory(
        successes: 0,
        failures: 3,
        updatedAt: start,
        now: start.add(const Duration(days: 60)),
      );
      expect(old.failures, 0);

      final legacy = decaySmartHistory(successes: 2, failures: 1);
      expect(legacy.successes, 2);
      expect(legacy.failures, 1);

      final clamped = decaySmartHistory(
        successes: -5,
        failures: 1000,
        updatedAt: start,
        now: start,
      );
      expect(clamped.successes, 0);
      expect(clamped.failures, 100);
    });

    test('slow paths earn penalties instead of tying with fast paths', () {
      int latency(int ms) => smartPriorityFor(
        profile: nl,
        sample: PathSample(meanMs: ms),
        countryMode: SmartCountryMode.exclude,
        selectedCountries: {'RU'},
      ).latency;
      expect(latency(400), 0);
      expect(latency(850), -2);
      expect(latency(1200), -4);
      expect(latency(2500), -6);
    });

    test('failed path remains worse despite favorite bonuses', () {
      final bad = smartPriorityFor(
        profile: nl,
        sample: const PathSample(meanMs: 0),
        countryMode: SmartCountryMode.prefer,
        selectedCountries: {'NL'},
        favoriteCountry: 'NL',
        preferredProtocol: ProxyProtocol.openflux,
        failures: 3,
      );
      expect(bad.latency, 0);
      expect(bad.reliability, -12);
      expect(
        scoreCandidate(
              sample: const PathSample(meanMs: 0),
              family: TransportFamily.other,
              net: const NetworkCondition(),
            ) -
            bad.total * 35,
        greaterThan(1000000),
      );
    });

    test('activity switch needs sustained demand and cooldown', () {
      bool decide(int seconds, Duration elapsed) => shouldSwitchForActivity(
        enabled: true,
        busySeconds: seconds,
        currentPingMs: 200,
        alternativePingMs: 90,
        sinceLastSwitch: elapsed,
        currentFailures: 1,
        alternativeFailures: 0,
      );
      expect(decide(10, const Duration(hours: 1)), isFalse);
      expect(decide(30, const Duration(minutes: 5)), isFalse);
      expect(decide(30, const Duration(minutes: 10)), isTrue);
    });
  });
  group('captive parse', () {
    test('204 is open', () {
      expect(
        interpretCaptiveResponse(
          status: 204,
          body: '',
          url: 'http://connectivitycheck.gstatic.com/generate_204',
        ),
        CaptiveVerdict.open,
      );
    });

    test('HTML login page is captive', () {
      expect(
        interpretCaptiveResponse(
          status: 200,
          body: '<html><form>WiFi Login</form></html>',
          url: 'http://connectivitycheck.gstatic.com/generate_204',
        ),
        CaptiveVerdict.captive,
      );
    });

    test('Apple Success is open', () {
      expect(
        interpretCaptiveResponse(
          status: 200,
          body: '<HTML><HEAD><TITLE>Success</TITLE></HEAD></HTML>',
          url: 'http://captive.apple.com/hotspot-detect.html',
        ),
        CaptiveVerdict.open,
      );
    });

    test('redirect to hotspot HTML is captive', () {
      expect(
        interpretCaptiveResponse(
          status: 302,
          body: '<html>hotspot portal</html>',
          url: 'http://connectivitycheck.gstatic.com/generate_204',
        ),
        CaptiveVerdict.captive,
      );
    });

    test('isCaptiveHtml matches login pages', () {
      expect(isCaptiveHtml(200, '<html>login</html>'), isTrue);
      expect(isCaptiveHtml(204, ''), isFalse);
    });
  });

  group('transport family', () {
    test('classifies udp / https / ws', () {
      expect(
        transportFamilyOf(_p('hy', protocol: ProxyProtocol.hysteria2)),
        TransportFamily.udpFast,
      );
      expect(
        transportFamilyOf(_p('wg', protocol: ProxyProtocol.wireguard)),
        TransportFamily.udpFast,
      );
      expect(
        transportFamilyOf(_p('nq', protocol: ProxyProtocol.naive, quic: true)),
        TransportFamily.udpFast,
      );
      expect(
        transportFamilyOf(_p('nh', protocol: ProxyProtocol.naive)),
        TransportFamily.httpsCamo,
      );
      expect(
        transportFamilyOf(_p('vl', transport: 'ws')),
        TransportFamily.wsGrpc,
      );
      expect(
        transportFamilyOf(_p('vl2', reality: true)),
        TransportFamily.httpsCamo,
      );
      expect(
        transportFamilyOf(
          _p(
            'tt',
            protocol: ProxyProtocol.trusttunnel,
            outbound: {'upstream_protocol': 'http3'},
          ),
        ),
        TransportFamily.udpFast,
      );
      expect(
        transportFamilyOf(_p('mieru', protocol: ProxyProtocol.mieru)),
        TransportFamily.httpsCamo,
      );
      expect(
        transportFamilyOf(_p('qwdtt', protocol: ProxyProtocol.qwdtt)),
        TransportFamily.udpFast,
      );
      expect(
        transportFamilyOf(_p('csqtt', protocol: ProxyProtocol.csqtt)),
        TransportFamily.udpFast,
      );
      expect(
        transportFamilyOf(_p('olc', protocol: ProxyProtocol.olcrtc)),
        TransportFamily.udpFast,
      );
    });

    test('detects REALITY', () {
      expect(profileHasReality(_p('r', reality: true)), isTrue);
      expect(profileHasReality(_p('n')), isFalse);
    });
  });

  group('scoring', () {
    test('lower RTT scores better', () {
      const net = NetworkCondition();
      final fast = scoreCandidate(
        sample: const PathSample(meanMs: 40, loss: 0),
        family: TransportFamily.httpsCamo,
        net: net,
      );
      final slow = scoreCandidate(
        sample: const PathSample(meanMs: 180, loss: 0),
        family: TransportFamily.httpsCamo,
        net: net,
      );
      expect(fast, lessThan(slow));
    });

    test('UDP family is penalized when UDP is blocked', () {
      const net = NetworkCondition(udpBlocked: true);
      final udp = scoreCandidate(
        sample: const PathSample(meanMs: 30, loss: 0),
        family: TransportFamily.udpFast,
        net: net,
      );
      final https = scoreCandidate(
        sample: const PathSample(meanMs: 80, loss: 0),
        family: TransportFamily.httpsCamo,
        net: net,
      );
      expect(https, lessThan(udp));
    });

    test('DPI prefers HTTPS camouflage and REALITY', () {
      const net = NetworkCondition(dpiLikely: true);
      final camo = scoreCandidate(
        sample: const PathSample(meanMs: 90, loss: 0),
        family: TransportFamily.httpsCamo,
        net: net,
        hasReality: true,
      );
      final udp = scoreCandidate(
        sample: const PathSample(meanMs: 40, loss: 0),
        family: TransportFamily.udpFast,
        net: net,
      );
      expect(camo, lessThan(udp));
    });

    test('dead samples score last', () {
      const net = NetworkCondition();
      expect(
        scoreCandidate(
          sample: const PathSample(loss: 1),
          family: TransportFamily.httpsCamo,
          net: net,
        ),
        1e9,
      );
    });

    test('pathSampleFromRtts computes mean jitter loss', () {
      final s = pathSampleFromRtts([40, 50, null, 60, 50]);
      expect(s.meanMs, 50);
      expect(s.loss, closeTo(0.2, 0.001));
      expect(s.jitterMs, greaterThan(0));
      expect(s.alive, isTrue);
    });

    test('rankCandidates orders by score', () {
      final a = _p('a', name: 'slow');
      final b = _p('b', name: 'fast');
      final ranked = rankCandidates(
        profiles: [a, b],
        samples: {
          'a': const PathSample(meanMs: 200, loss: 0),
          'b': const PathSample(meanMs: 40, loss: 0),
        },
        net: const NetworkCondition(),
      );
      expect(ranked.first.profile.id, 'b');
    });
  });

  group('shortlist', () {
    test('country preference leaves room for other transports', () {
      final nodes = [
        for (var i = 0; i < 20; i++)
          _p('local$i', name: 'NL $i', server: 'local$i.example.com'),
        _p('https', protocol: ProxyProtocol.naive, name: 'US Naive'),
        _p('grpc', transport: 'grpc', name: 'DE gRPC'),
      ];
      final list = shortlistProfiles(
        eligible: nodes,
        countryCode: 'NL',
        max: 6,
      );
      expect(list.length, 6);
      expect(list.take(2).every((p) => p.countryCode == 'NL'), isTrue);
      expect(list.any((p) => p.id == 'https'), isTrue);
      expect(list.any((p) => p.id == 'grpc'), isTrue);
    });

    test('keeps last winner and mixes families', () {
      final nodes = [
        _p('w', protocol: ProxyProtocol.hysteria2, name: 'DE HY2'),
        for (var i = 0; i < 20; i++)
          _p('v$i', name: 'NL $i', server: 'v$i.example.com'),
        _p('n', protocol: ProxyProtocol.naive, name: 'US Naive'),
        _p('g', transport: 'grpc', name: 'TR gRPC', server: 'g.example.com'),
      ];
      final list = shortlistProfiles(
        eligible: nodes,
        lastWinnerId: 'n',
        max: 8,
      );
      expect(list.length, 8);
      expect(list.first.id, 'n');
      expect(list.any((p) => p.id == 'w'), isTrue);
      expect(list.any((p) => p.id == 'g'), isTrue);
    });
  });

  group('ladder', () {
    test('held node is not replaced by a better ranked server', () {
      final held = _p('held', name: 'Manual');
      final better = _p('best', name: 'Best', server: 'other.example.com');
      final ranked = rankCandidates(
        profiles: [better, held],
        samples: {
          'best': const PathSample(meanMs: 20, loss: 0),
          'held': const PathSample(meanMs: 200, loss: 0),
        },
        net: const NetworkCondition(),
      );
      final attempts = buildSmartAttempts(
        ranked: ranked,
        eligible: [held, better],
        held: held,
      );
      expect(attempts.first.profile.id, 'held');
      expect(attempts.any((a) => a.profile.id == 'best'), isFalse);
    });

    test('plain TCP loses to gRPC even with a better ping', () {
      final tcp = _p('tcp', name: 'TCP');
      final grpc = _p('grpc', name: 'gRPC', transport: 'grpc');
      final ranked = rankCandidates(
        profiles: [tcp, grpc],
        samples: {
          'tcp': const PathSample(meanMs: 40, loss: 0),
          'grpc': const PathSample(meanMs: 90, loss: 0),
        },
        net: const NetworkCondition(),
      );
      expect(ranked.first.profile.id, 'grpc');
    });

    test('does not downgrade gRPC to a plain TCP sibling', () {
      final grpc = _p('grpc', name: 'gRPC', transport: 'grpc');
      final tcp = _p('tcp', name: 'TCP');
      final ranked = rankCandidates(
        profiles: [grpc, tcp],
        samples: {
          'grpc': const PathSample(meanMs: 90, loss: 0),
          'tcp': const PathSample(meanMs: 40, loss: 0),
        },
        net: const NetworkCondition(),
      );
      final attempts = buildSmartAttempts(
        ranked: ranked,
        eligible: [grpc, tcp],
      );
      expect(attempts.map((a) => a.profile.id).toList(), ['grpc']);
    });

    test('WireGuard 3ms ping does not beat VLESS', () {
      final wg = _p('wg', protocol: ProxyProtocol.wireguard, name: 'WG');
      final vless = _p('v', name: 'VLESS', transport: 'grpc');
      final ranked = rankCandidates(
        profiles: [wg, vless],
        samples: {
          'wg': const PathSample(meanMs: 3, loss: 0),
          'v': const PathSample(meanMs: 80, loss: 0),
        },
        net: const NetworkCondition(),
      );
      expect(ranked.first.profile.id, 'v');
    });

    test('ladder tries other families before WireGuard', () {
      final wg = _p(
        'wg',
        protocol: ProxyProtocol.wireguard,
        name: 'WG',
        server: 'wg.example.com',
      );
      final vless = _p('v', name: 'VLESS', transport: 'grpc');
      final ranked = rankCandidates(
        profiles: [wg, vless],
        samples: {
          'wg': const PathSample(meanMs: 3, loss: 0),
          'v': const PathSample(meanMs: 80, loss: 0),
        },
        net: const NetworkCondition(),
      );
      final attempts = buildSmartAttempts(
        ranked: ranked,
        eligible: [wg, vless],
        maxStarts: 6,
      );
      expect(attempts.first.profile.id, 'v');
      expect(attempts.any((a) => a.profile.id == 'wg'), isTrue);
      expect(attempts.last.profile.id, 'wg');
    });

    test('dpiLikely adds a fragment retry', () {
      final a = _p('a');
      final ranked = rankCandidates(
        profiles: [a],
        samples: {'a': const PathSample(meanMs: 40, loss: 0)},
        net: const NetworkCondition(dpiLikely: true),
      );
      final attempts = buildSmartAttempts(
        ranked: ranked,
        eligible: [a],
        dpiLikely: true,
        maxStarts: 4,
      );
      expect(attempts.length, 2);
      expect(attempts.first.fragment, isFalse);
      expect(attempts.last.fragment, isTrue);
      expect(attempts.last.profile.id, 'a');
    });

    test('DPI retry keeps a slot when the ladder is full', () {
      final nodes = [
        for (var i = 0; i < 4; i++) _p('v$i', server: 'v$i.example.com'),
      ];
      final ranked = rankCandidates(
        profiles: nodes,
        samples: {
          for (final p in nodes) p.id: const PathSample(meanMs: 40, loss: 0),
        },
        net: const NetworkCondition(dpiLikely: true),
      );
      final attempts = buildSmartAttempts(
        ranked: ranked,
        eligible: nodes,
        dpiLikely: true,
        maxStarts: 3,
      );
      expect(attempts.length, 3);
      expect(attempts.first.profile.id, 'v0');
      expect(attempts.last.profile.id, 'v0');
      expect(attempts.last.fragment, isTrue);
    });

    test('DPI retry does not repeat a core without fragmentation', () {
      final naive = _p('n', protocol: ProxyProtocol.naive);
      final ranked = rankCandidates(
        profiles: [naive],
        samples: {'n': const PathSample(meanMs: 40, loss: 0)},
        net: const NetworkCondition(dpiLikely: true),
      );
      final attempts = buildSmartAttempts(
        ranked: ranked,
        eligible: [naive],
        dpiLikely: true,
      );
      expect(attempts.length, 1);
      expect(attempts.single.fragment, isFalse);
    });
  });

  group('winners', () {
    test('round-trips json', () {
      final map = {
        'android': const SmartConnectWinner(
          profileId: 'abc',
          family: TransportFamily.httpsCamo,
        ),
      };
      final decoded = decodeSmartWinners(encodeSmartWinners(map));
      expect(decoded['android']?.profileId, 'abc');
      expect(decoded['android']?.family, TransportFamily.httpsCamo);
    });
  });

  group('tunnel verify ports', () {
    test('xray naive expose socks; awg never; trusttunnel only on desktop', () {
      expect(liveSocksPort(VpnCoreId.xray, _p('x')), 10808);
      expect(
        liveSocksPort(
          VpnCoreId.singbox,
          _p('n', protocol: ProxyProtocol.naive),
        ),
        10810,
      );
      expect(liveSocksPort(VpnCoreId.singbox, _p('v')), 10810);
      expect(liveHttpPort(VpnCoreId.xray, _p('x')), 10807);
      expect(liveHttpPort(VpnCoreId.singbox, _p('v')), isNull);
      expect(
        liveSocksPort(
          VpnCoreId.singbox,
          _p('wg', protocol: ProxyProtocol.wireguard),
        ),
        10814,
      );
      expect(
        liveSocksPort(
          VpnCoreId.amneziaWg,
          _p('w', protocol: ProxyProtocol.awg),
        ),
        isNull,
      );
      final tt = liveSocksPort(
        VpnCoreId.trusttunnel,
        _p('t', protocol: ProxyProtocol.trusttunnel),
      );
      // Desktop opens SOCKS; Android TrustTunnel is TUN-only.
      if (isDesktopHost) {
        expect(tt, 10813);
      } else {
        expect(tt, isNull);
      }
      expect(isTunOnlyLiveCore(VpnCoreId.amneziaWg), isTrue);
      expect(
        isTunOnlyLiveCore(VpnCoreId.trusttunnel),
        isDesktopHost ? isFalse : isTrue,
      );
    });

    test('HEAD generate_204 goes through SOCKS5, not HTTP CONNECT', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      server.listen((client) {
        var step = 0;
        final pending = <int>[];
        client.listen((chunk) {
          pending.addAll(chunk);
          if (step == 0 && pending.length >= 3) {
            expect(pending[0], 0x05);
            expect(pending[1], 0x01);
            pending.removeRange(0, 3);
            client.add(const [0x05, 0x00]);
            step = 1;
          }
          if (step == 1 && pending.length >= 5 && pending[0] == 0x05) {
            final hostLen = pending[4];
            final need = 5 + hostLen + 2;
            if (pending.length >= need) {
              pending.removeRange(0, need);
              client.add(const [0x05, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0]);
              step = 2;
            }
          }
          if (step == 2) {
            client.add(
              utf8.encode(
                'HTTP/1.1 204 No Content\r\nConnection: close\r\n\r\n',
              ),
            );
            client.close();
            step = 3;
          }
        });
      });

      final result = await verifyTunnelThroughSocks(
        proxyHost: '127.0.0.1',
        proxyPort: server.port,
        url: 'http://example.test/generate_204',
        attempts: 1,
        requireBothUrls: false,
      );
      expect(result.ok, isTrue, reason: result.error);
    });

    test(
      'soft-pass opt-in keeps tunnel if SOCKS connected without HTTP',
      () async {
        final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(server.close);
        server.listen((client) {
          var step = 0;
          final pending = <int>[];
          client.listen((chunk) {
            pending.addAll(chunk);
            if (step == 0 && pending.length >= 3) {
              pending.removeRange(0, 3);
              client.add(const [0x05, 0x00]);
              step = 1;
            }
            if (step == 1 && pending.length >= 5 && pending[0] == 0x05) {
              final hostLen = pending[4];
              final need = 5 + hostLen + 2;
              if (pending.length >= need) {
                pending.removeRange(0, need);
                client.add(const [0x05, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0]);
                step = 2;
              }
            }
          });
        });

        final soft = await verifyTunnelThroughSocks(
          proxyHost: '127.0.0.1',
          proxyPort: server.port,
          url: 'http://example.test/generate_204',
          timeout: const Duration(milliseconds: 80),
          attempts: 1,
          acceptSocksWithoutHttp: true,
          requireBothUrls: false,
        );
        expect(soft.ok, isTrue);
        expect(soft.isSoftPass, isTrue);

        final strict = await verifyTunnelThroughSocks(
          proxyHost: '127.0.0.1',
          proxyPort: server.port,
          url: 'http://example.test/generate_204',
          timeout: const Duration(milliseconds: 80),
          attempts: 1,
          requireBothUrls: false,
        );
        expect(strict.ok, isFalse);
      },
    );
  });
}
