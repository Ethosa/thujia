import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/features/vpn/core_router.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/ping_service.dart';
import 'package:vpn_mastery/services/through_http_probe.dart';

void main() {
  test('adds https when the scheme is missing', () {
    expect(normalizePingTestUrl('t.me'), 'https://t.me');
    expect(normalizePingTestUrl('instagram.com'), 'https://instagram.com');
  });

  test('strips a lone trailing slash so t.me and t.me/ match', () {
    expect(normalizePingTestUrl('https://t.me/'), 'https://t.me');
    expect(
      normalizePingTestUrl('https://www.gstatic.com/generate_204'),
      'https://www.gstatic.com/generate_204',
    );
  });

  test('built-in presets include Instagram, Telegram, X and YouTube', () {
    expect(
      kPingTestUrlPresets,
      containsAll([
        'https://www.instagram.com',
        'https://t.me',
        'https://x.com',
        'https://www.youtube.com/generate_204',
      ]),
    );
  });

  test('saving a built-in URL does not duplicate it in custom list', () {
    expect(
      mergePingTestUrlCustom(
        saved: const ['https://example.com'],
        candidate: 'https://t.me/',
      ),
      ['https://example.com'],
    );
  });

  test('saving a new URL appends it once', () {
    expect(
      mergePingTestUrlCustom(
        saved: const ['https://example.com'],
        candidate: 'reddit.com',
      ),
      ['https://example.com', 'https://reddit.com'],
    );
    expect(
      mergePingTestUrlCustom(
        saved: const ['https://reddit.com'],
        candidate: 'https://reddit.com',
      ),
      ['https://reddit.com'],
    );
  });

  test('custom list drops built-ins and empty duplicates', () {
    expect(
      sanitizePingTestUrlCustom([
        'https://t.me/',
        'https://mine.test/',
        'mine.test',
        '  ',
      ]),
      ['https://mine.test'],
    );
  });

  test('auto-ping interval prefs default to 30 seconds', () {
    expect(AutoPingIntervalX.fromPrefs(null), AutoPingInterval.every30s);
    expect(AutoPingIntervalX.fromPrefs('every15s').seconds, 15);
    expect(
      AutoPingIntervalX.fromPrefs('every5m').duration,
      const Duration(minutes: 5),
    );
  });

  test('parseIcmpLatencyMs reads RTT, not process wall time', () {
    expect(
      parseIcmpLatencyMs(
        'Reply from 1.1.1.1: bytes=32 time=23ms TTL=57',
      ),
      23,
    );
    expect(
      parseIcmpLatencyMs(
        '64 bytes from 1.1.1.1: icmp_seq=1 ttl=57 time=12.4 ms',
      ),
      12,
    );
    expect(
      parseIcmpLatencyMs(
        'Approximate round trip times in milli-seconds:\r\n'
        '    Minimum = 20ms, Maximum = 20ms, Average = 20ms',
      ),
      20,
    );
    expect(parseIcmpLatencyMs('Request timed out.'), isNull);
  });

  test('legacy ping prefs migrate icmp→tcp and http→through', () {
    expect(PingMethodX.fromPrefs('icmp'), PingMethod.tcp);
    expect(PingMethodX.fromPrefs('http'), PingMethod.through);
    expect(PingMethodX.fromPrefs('through'), PingMethod.through);
    expect(PingMethodX.fromPrefs('tcp'), PingMethod.tcp);
    expect(PingMethodX.fromPrefs(null), PingMethod.through);
  });

  test('through HTTP probe prefers HEAD only for generate_204', () {
    expect(
      preferHeadForThroughUrl('https://www.gstatic.com/generate_204'),
      isTrue,
    );
    expect(
      preferHeadForThroughUrl('https://www.youtube.com/generate_204'),
      isTrue,
    );
    expect(preferHeadForThroughUrl('https://t.me'), isFalse);
    expect(preferHeadForThroughUrl('https://www.instagram.com'), isFalse);
    expect(isThroughProbeStatusOk(204), isTrue);
    expect(isThroughProbeStatusOk(200), isTrue);
    expect(isThroughProbeStatusOk(404), isFalse);
    expect(isThroughProbeStatusOk(499), isFalse);
    expect(isThroughProbeStatusOk(500), isFalse);
    expect(isThroughProbeStatusOk(199), isFalse);
    const checkUrl = 'https://www.gstatic.com/generate_204';
    expect(isThroughProbeStatusOk(204, url: checkUrl), isTrue);
    expect(isThroughProbeStatusOk(200, url: checkUrl), isFalse);
    expect(isThroughProbeStatusOk(302, url: checkUrl), isFalse);
  });

  test('through batch constants allow retries within channel budget', () {
    expect(kThroughBatchHttpConcurrency, 48);
    expect(kThroughBatchHttpTimeout.inSeconds, 4);
    expect(kThroughBatchProbeTimeout.inSeconds, 28);
    expect(
      kThroughBatchProbeTimeout.inSeconds,
      greaterThan(kThroughProbeTimeout.inSeconds),
    );
  });

  test('latencyProbeUrl keeps the user-selected site', () {
    expect(latencyProbeUrl('https://t.me'), 'https://t.me');
    expect(latencyProbeUrl('https://www.instagram.com'), 'https://www.instagram.com');
    expect(
      latencyProbeUrl('https://www.gstatic.com/generate_204'),
      'https://www.gstatic.com/generate_204',
    );
    expect(
      latencyProbeUrl('https://cp.cloudflare.com'),
      'https://cp.cloudflare.com',
    );
    expect(latencyProbeUrl('ya.ru'), 'https://ya.ru');
  });

  test('socksFriendlyThroughUrl keeps the same host', () {
    expect(socksFriendlyThroughUrl('https://t.me'), 'https://t.me');
    expect(
      socksFriendlyThroughUrl('https://www.gstatic.com/generate_204'),
      'https://www.gstatic.com/generate_204',
    );
    expect(
      socksFriendlyThroughUrl('https://www.google.com/generate_204'),
      'https://www.google.com/generate_204',
    );
  });

  test('sanitizePingMs rejects fake 0 ms readings', () {
    expect(sanitizePingMs(null), isNull);
    expect(sanitizePingMs(0), isNull);
    expect(sanitizePingMs(-1), isNull);
    expect(sanitizePingMs(1), 1);
    expect(sanitizePingMs(146), 146);
  });

  test('canProbeThrough covers HTTP-inbound and SOCKS sidecars', () {
    Profile p(ProxyProtocol proto) => Profile(
      id: proto.name,
      name: proto.name,
      protocol: proto,
      server: 'example.com',
      serverPort: 443,
      outbound: const {},
    );
    expect(PingService.canProbeThrough(p(ProxyProtocol.vless)), isTrue);
    expect(PingService.canProbeThrough(p(ProxyProtocol.vmess)), isTrue);
    expect(PingService.canProbeThrough(p(ProxyProtocol.hysteria2)), isTrue);
    expect(PingService.canProbeThrough(p(ProxyProtocol.tuic)), isTrue);
    expect(PingService.canProbeThrough(p(ProxyProtocol.anytls)), isTrue);
    expect(PingService.canProbeThrough(p(ProxyProtocol.naive)), isTrue);
    expect(PingService.canProbeThrough(p(ProxyProtocol.mieru)), isTrue);
    expect(PingService.canProbeThrough(p(ProxyProtocol.trusttunnel)), isTrue);
    expect(PingService.isSocksSidecarProbe(p(ProxyProtocol.mieru)), isFalse);
    expect(
      PingService.isSocksSidecarProbe(
        p(ProxyProtocol.mieru),
        core: VpnCoreId.mieru,
      ),
      isTrue,
    );
    expect(PingService.isSocksSidecarProbe(p(ProxyProtocol.naive)), isFalse);
    expect(PingService.canProbeThrough(p(ProxyProtocol.olcrtc)), isTrue);
    expect(PingService.canProbeThrough(p(ProxyProtocol.wireguard)), isFalse);
  });

  test('tcp ping is allowed for non-mtproto; mtproto is not parsed', () async {
    final svc = PingService();
    final olc = Profile(
      id: 'olc',
      name: 'OLCRTC',
      protocol: ProxyProtocol.olcrtc,
      server: '127.0.0.1',
      serverPort: 1,
      outbound: const {'transport': 'datachannel'},
    );
    expect(await svc.ping(olc, method: PingMethod.tcp), isNull);
  });
}
