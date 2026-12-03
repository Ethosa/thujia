import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:vpn_mastery/features/vpn/awg_config.dart';
import 'package:vpn_mastery/features/vpn/core_router.dart';
import 'package:vpn_mastery/models/profile.dart';

enum AutoPingInterval {
  every15s(15),
  every30s(30),
  every1m(60),
  every2m(120),
  every5m(300);

  const AutoPingInterval(this.seconds);
  final int seconds;
  Duration get duration => Duration(seconds: seconds);
}

extension AutoPingIntervalX on AutoPingInterval {
  String get prefsValue => name;

  static AutoPingInterval fromPrefs(String? raw) =>
      AutoPingInterval.values.firstWhere(
        (e) => e.name == raw,
        orElse: () => AutoPingInterval.every30s,
      );
}

enum PingMethod {
  /// TCP connect to proxy host:port.
  tcp,

  /// Hit a website through the node's outbound — latency and optional speed.
  through,
}

/// What the through/TCP ping batch is doing right now (UI progress).
enum PingProgressPhase {
  idle,
  starting,
  xray,
  singbox,
  mihomo,
  socks,
  wireguard,
  awg,
  host,
  tcp,
  finishing,
}

/// Through-ping / TCP workers. Explicit «Ping» is a burst; auto-ping stays light.
/// Phones get a smaller burst: 48 inbounds plus 1 MB speed downloads per node
/// pinned the CPU and made the UI crawl on mid-range devices.
const kPingThroughWorkersInteractive = 32;
const kPingThroughWorkersBackground = 3;
const kPingSocksWorkersInteractive = 8;
const kPingSocksWorkersBackground = 2;
const kPingTcpWorkersInteractive = 16;
const kPingTcpWorkersBackground = 3;
const kPingHostWorkers = 8;

/// Method-channel wait for one through-probe. Burst workers queue in :probe.
const kThroughProbeTimeout = Duration(seconds: 12);

/// Method-channel wait for a multi-inbound through-batch (one miss wave).
const kThroughBatchProbeTimeout = Duration(seconds: 28);

/// Parallel HTTP probes inside one core process. A chunk is this wide.
const kThroughBatchHttpConcurrency = 48;

/// Interactive through-ping runs this many batch processes at once.
const kPingThroughParallelChunksInteractive = 2;

/// Background auto-ping stays on one batch process.
const kPingThroughParallelChunksBackground = 1;

/// Port gap between parallel probe chunks so inbounds do not overlap.
const kPingThroughChunkPortStride = 64;

/// How many HTTP handshakes may run inside one probe core at once.
///
/// 48 is fine on a desktop; on a phone it means two Go runtimes plus up to 96
/// concurrent TLS handshakes, which starves the UI thread and makes the whole
/// app crawl during a ping. Phones get a window sized to their core count.
int throughBatchHttpConcurrency({required bool desktop}) {
  if (desktop) return kThroughBatchHttpConcurrency;
  final cores = Platform.numberOfProcessors;
  // Three handshakes per core keeps TLS work overlapped without starving the
  // Flutter UI and the tunnel process on a phone.
  return (cores * 3).clamp(12, 32);
}

/// Probe core processes running side by side.
int throughParallelChunks({required bool interactive, required bool desktop}) {
  if (!interactive) return kPingThroughParallelChunksBackground;
  if (desktop) return kPingThroughParallelChunksInteractive;
  // One process is enough to saturate a phone's network; a second one only
  // doubles the CPU cost.
  return 1;
}

/// A probe result belongs to the generation and route epoch that started it.
/// Connect/disconnect bumps the epoch; those replies must not be stored as dead.
bool pingResultIsCurrent({
  required int gen,
  required int currentGen,
  required int epoch,
  required int currentEpoch,
  required bool routeHeld,
}) {
  return gen == currentGen && epoch == currentEpoch && !routeHeld;
}

/// Per-request HTTP budget for through-batch (handshake + TTFB).
const kThroughBatchHttpTimeout = Duration(seconds: 4);

String encodePingMsCache(Map<String, int?> pings) =>
    jsonEncode({for (final e in pings.entries) e.key: e.value});

Map<String, int?> decodePingMsCache(String? raw) {
  if (raw == null || raw.isEmpty) return {};
  try {
    final map = jsonDecode(raw);
    if (map is! Map) return {};
    return {
      for (final e in map.entries)
        '${e.key}': e.value == null ? null : (e.value as num).toInt(),
    };
  } catch (_) {
    return {};
  }
}

String encodePingMbpsCache(Map<String, double?> speeds) =>
    jsonEncode({for (final e in speeds.entries) e.key: e.value});

Map<String, double?> decodePingMbpsCache(String? raw) {
  if (raw == null || raw.isEmpty) return {};
  try {
    final map = jsonDecode(raw);
    if (map is! Map) return {};
    return {
      for (final e in map.entries)
        '${e.key}': e.value == null ? null : (e.value as num).toDouble(),
    };
  } catch (_) {
    return {};
  }
}

/// Default generate_204 used by sing-box urltest.
const kDefaultPingTestUrl = 'https://www.gstatic.com/generate_204';

/// An HTTPS 204 proves both tunneling and TLS to the expected origin.
const kThroughLatencyUrl = 'https://www.gstatic.com/generate_204';

/// Android/iOS block cleartext in the :probe process — HTTPS only there.
const kThroughLatencyUrlSecure = 'https://www.gstatic.com/generate_204';

const kPingTestUrlPresets = <String>[
  'https://www.gstatic.com/generate_204',
  'https://cp.cloudflare.com',
  'https://www.google.com/generate_204',
  'https://ya.ru',
  'https://www.instagram.com',
  'https://t.me',
  'https://x.com',
  'https://www.youtube.com/generate_204',
];

String normalizePingTestUrl(String raw) {
  var s = raw.trim();
  if (s.isEmpty) return kDefaultPingTestUrl;
  if (!s.contains('://')) s = 'https://$s';
  final uri = Uri.tryParse(s);
  if (uri == null || uri.host.isEmpty) return kDefaultPingTestUrl;
  final path = uri.path == '/' ? '' : uri.path;
  return uri.replace(path: path).toString();
}

/// Keep the user's site. Do not substitute another host.
String latencyProbeUrl(String raw) {
  return normalizePingTestUrl(raw);
}

/// Platform-safe URL for through-ping (Android cleartext policy).
/// Same host as [raw]; only upgrades http→https on Android.
String platformThroughProbeUrl(String raw) {
  var url = normalizePingTestUrl(raw);
  if (Platform.isAndroid || Platform.isIOS) {
    if (url.startsWith('http://')) {
      url = url.replaceFirst('http://', 'https://');
    }
  }
  return url;
}

/// True for empty generate_204 probes (one HTTP RTT, same as Happ / sing-box urltest).
bool isGenerate204Url(String url) {
  final path = (Uri.tryParse(url)?.path ?? '').toLowerCase();
  return path.contains('generate_204') || path.contains('generate204');
}

/// Preserve HTTPS: an HTTP-only path is not evidence that VPN traffic works.
String socksFriendlyThroughUrl(String raw) {
  return platformThroughProbeUrl(raw);
}

/// Reject sub-ms / zero readings — cached DNS and timer resolution, not RTT.
int? sanitizePingMs(int? ms) {
  if (ms == null || ms < 1) return null;
  return ms.clamp(1, 60000);
}

/// Through-path RTT below this is almost always a bogus local SOCKS/TCP reading.
/// Keep low enough that real nearby nodes (often 8–20 ms via generate_204) survive.
const minThroughPingMs = 5;

/// Drop fake «1 ms» sidecar / TCP-fallback readings in through mode.
int? sanitizeThroughPingMs(int? ms) {
  if (ms == null || ms < minThroughPingMs) return null;
  return ms.clamp(minThroughPingMs, 60000);
}

/// Parse RTT from system `ping` output (Windows / Linux / macOS).
/// Returns null if the reply line is missing — never use process wall-clock.
int? parseIcmpLatencyMs(String output) {
  final text = output.trim();
  if (text.isEmpty) return null;
  // Prefer summary average when present (Windows).
  final avg = RegExp(
    r'(?:Average|Среднее)\s*=\s*([\d.]+)\s*(?:ms|мс)',
    caseSensitive: false,
  ).firstMatch(text);
  if (avg != null) {
    final v = double.tryParse(avg.group(1)!);
    if (v != null && v >= 0) return sanitizePingMs(v < 1 ? 1 : v.round());
  }
  final reply = RegExp(
    r'(?:time|время)\s*[=<]\s*([\d.]+)\s*(?:ms|мс)',
    caseSensitive: false,
  ).firstMatch(text);
  if (reply != null) {
    final v = double.tryParse(reply.group(1)!);
    if (v != null && v >= 0) return sanitizePingMs(v < 1 ? 1 : v.round());
  }
  return null;
}

/// Built-in sites plus user-saved URLs, builtins first, no duplicates.
List<String> mergePingTestUrlCustom({
  required Iterable<String> saved,
  required String candidate,
}) {
  final url = normalizePingTestUrl(candidate);
  if (kPingTestUrlPresets.contains(url)) {
    return sanitizePingTestUrlCustom(saved);
  }
  final next = sanitizePingTestUrlCustom(saved);
  if (next.contains(url)) return next;
  return [...next, url];
}

List<String> sanitizePingTestUrlCustom(Iterable<String> raw) {
  final seen = <String>{};
  final out = <String>[];
  for (final item in raw) {
    final url = normalizePingTestUrl(item);
    if (kPingTestUrlPresets.contains(url)) continue;
    if (!seen.add(url)) continue;
    out.add(url);
  }
  return out;
}

extension PingMethodX on PingMethod {
  String get prefsValue => name;

  /// Old prefs: `icmp`/`tcp` → tcp. Missing or `http` → through (honest default).
  static PingMethod fromPrefs(String? raw) {
    if (raw == 'tcp' || raw == 'icmp') return PingMethod.tcp;
    return PingMethod.through;
  }
}

class ThroughPingGroups {
  const ThroughPingGroups({
    required this.xray,
    required this.box,
    required this.mihomo,
    required this.socks,
    required this.wireguard,
    required this.awgNative,
    required this.hostPing,
  });

  final List<Profile> xray;
  final List<Profile> box;
  final List<Profile> mihomo;
  final List<Profile> socks;
  final List<Profile> wireguard;
  final List<Profile> awgNative;
  final List<Profile> hostPing;
}

class PingService {
  /// UDP-only transports where TCP connect to host:port is not a latency signal.
  /// TUIC still through-probes (SOCKS/hev like HY2). TrustTunnel H3 is TUN-only
  /// on Android.
  static bool isUdpTunnel(Profile profile) =>
      profile.protocol == ProxyProtocol.trusttunnel &&
      '${profile.outbound['upstream_protocol'] ?? ''}'.toLowerCase() == 'http3';

  /// AWG / vanilla WireGuard — through-probe (native AWG or sing-box WG).
  static bool isWireGuardThrough(Profile profile) =>
      profile.protocol == ProxyProtocol.awg ||
      profile.protocol == ProxyProtocol.wireguard;

  /// AmneziaWG — junk handshake; never probe as vanilla WireGuard.
  static bool isAmneziaWg(Profile profile) =>
      profile.protocol == ProxyProtocol.awg;

  /// Profiles that can run a real through-path latency check.
  static bool canProbeThrough(Profile profile, {VpnCoreId? core}) {
    if (profile.protocol == ProxyProtocol.trusttunnel &&
        '${profile.outbound['upstream_protocol'] ?? ''}'.toLowerCase() ==
            'http3') {
      return false;
    }
    if (core == VpnCoreId.mihomo) {
      return CoreRouter.supportedByMihomo.contains(profile.protocol);
    }
    return switch (profile.protocol) {
      ProxyProtocol.vless ||
      ProxyProtocol.vmess ||
      ProxyProtocol.trojan ||
      ProxyProtocol.shadowsocks ||
      ProxyProtocol.socks5 ||
      ProxyProtocol.httpProxy ||
      ProxyProtocol.hysteria2 ||
      ProxyProtocol.naive ||
      ProxyProtocol.anytls ||
      ProxyProtocol.tuic ||
      ProxyProtocol.mieru ||
      ProxyProtocol.trusttunnel ||
      ProxyProtocol.qwdtt ||
      ProxyProtocol.csqtt ||
      ProxyProtocol.openflux ||
      ProxyProtocol.olcrtc => true,
      _ => false,
    };
  }

  /// Sidecar cores expose SOCKS5 — probed without TUN.
  static bool isSocksSidecarProbe(Profile profile, {VpnCoreId? core}) {
    if (core == VpnCoreId.mihomo) return true;
    return switch (profile.protocol) {
      // Mieru is sidecar-only on desktop; on mobile libbox carries it
      // natively. TrustTunnel uses the :tt sidecar on every platform until
      // its outbound is in the pinned sing-box source.
      ProxyProtocol.mieru => core == VpnCoreId.mieru,
      ProxyProtocol.trusttunnel => core == VpnCoreId.trusttunnel,
      ProxyProtocol.qwdtt ||
      ProxyProtocol.csqtt ||
      ProxyProtocol.openflux ||
      ProxyProtocol.olcrtc => true,
      _ => false,
    };
  }

  /// AWG has no SOCKS on Android; TrustTunnel is TUN-only there. Host RTT
  /// instead of leaving the row blank.
  static bool usesHostEndpointThrough(
    Profile profile, {
    required bool desktop,
  }) {
    if (isAmneziaWg(profile)) return !desktop;
    if (isUdpTunnel(profile)) return true;
    return false;
  }

  /// Split a mixed list so Xray / libbox / SOCKS / host pings can overlap.
  static ThroughPingGroups groupThroughTargets({
    required Iterable<Profile> batch,
    VpnCorePreference preference = VpnCorePreference.auto,
    bool desktop = false,
  }) {
    final xray = <Profile>[];
    final box = <Profile>[];
    final mihomo = <Profile>[];
    final socks = <Profile>[];
    final wireguard = <Profile>[];
    final awgNative = <Profile>[];
    final hostPing = <Profile>[];
    for (final p in batch) {
      if (isAmneziaWg(p)) {
        // Desktop keeps the amneziawg-android sidecar. Android cannot carry a
        // WireGuard endpoint through the isolated probe process (no
        // VpnService), so offline AWG rows fall back to host RTT. The live
        // selected node is probed through the native mixed inbound.
        if (desktop) {
          awgNative.add(p);
        } else {
          hostPing.add(p);
        }
        continue;
      }
      if (isWireGuardThrough(p)) {
        wireguard.add(p);
        continue;
      }
      if (usesHostEndpointThrough(p, desktop: desktop)) {
        hostPing.add(p);
        continue;
      }
      final resolved = CoreRouter.resolve(p, preference: preference);
      if (!canProbeThrough(p, core: resolved.core) || !resolved.isOk) {
        hostPing.add(p);
        continue;
      }
      final core = resolved.core!;
      if (isSocksSidecarProbe(p, core: core)) {
        socks.add(p);
      } else if (core == VpnCoreId.xray) {
        xray.add(p);
      } else if (core == VpnCoreId.mihomo) {
        mihomo.add(p);
      } else if (core == VpnCoreId.singbox) {
        box.add(p);
      } else {
        hostPing.add(p);
      }
    }
    return ThroughPingGroups(
      xray: xray,
      box: box,
      mihomo: mihomo,
      socks: socks,
      wireguard: wireguard,
      awgNative: awgNative,
      hostPing: hostPing,
    );
  }

  Future<int?> ping(Profile profile, {PingMethod method = PingMethod.tcp}) {
    if (method == PingMethod.through) {
      return Future<int?>.value(null);
    }
    if (isUdpTunnel(profile)) return pingUdpEndpoint(profile);
    return pingTcp(
      profile.server,
      profile.serverPort <= 0 ? 443 : profile.serverPort,
    );
  }

  /// UDP tunnels have no TCP handshake — ICMP RTT to the host only.
  /// Never use DNS lookup time (cached resolve → fake «0 ms»).
  Future<int?> pingUdpEndpoint(Profile profile) async {
    final host = profile.server.trim();
    if (host.isEmpty || host == 'awg') return null;
    return pingIcmp(host);
  }

  /// ICMP/TCP to the proxy host. Used only for the TCP ping method, never as
  /// a stand-in for through-outbound generate_204.
  Future<int?> endpointPing(Profile profile) async {
    var host = profile.server.trim();
    var port = profile.serverPort;
    if (isAmneziaWg(profile) &&
        (host.isEmpty || host == 'awg' || host == '-')) {
      try {
        final ob = AwgConfigBuilder.wireGuardOutbound(profile);
        host = '${ob['server'] ?? ''}'.trim();
        port = ob['server_port'] is int
            ? ob['server_port'] as int
            : int.tryParse('${ob['server_port']}') ?? port;
      } catch (_) {}
    }
    if (host.isEmpty || host == 'awg' || host == '-') return null;
    final udpish =
        isWireGuardThrough(profile) ||
        isUdpTunnel(profile) ||
        profile.protocol == ProxyProtocol.hysteria2 ||
        profile.protocol == ProxyProtocol.olcrtc;
    if (udpish) {
      final icmp = await pingIcmp(host);
      if (icmp != null) return icmp;
    }
    if (port <= 0) {
      port =
          profile.protocol == ProxyProtocol.olcrtc ||
              profile.protocol == ProxyProtocol.trusttunnel
          ? 443
          : 0;
    }
    if (port <= 0) return null;
    return pingTcp(host, port);
  }

  Future<int?> pingDns(String host) async {
    if (host.isEmpty) return null;
    final sw = Stopwatch()..start();
    try {
      final list = await InternetAddress.lookup(
        host,
      ).timeout(const Duration(seconds: 2));
      sw.stop();
      if (list.isEmpty) return null;
      return sanitizePingMs(sw.elapsedMilliseconds);
    } catch (_) {
      return null;
    }
  }

  Future<int?> pingTcp(
    String host,
    int port, {
    Duration timeout = const Duration(seconds: 2),
  }) async {
    if (host.isEmpty || port <= 0) return null;
    final sw = Stopwatch()..start();
    try {
      final socket = await Socket.connect(host, port, timeout: timeout);
      sw.stop();
      socket.destroy();
      return sanitizePingMs(sw.elapsedMilliseconds);
    } catch (_) {
      return null;
    }
  }

  Future<int?> pingIcmp(String host) async {
    if (host.isEmpty) return null;
    try {
      final result = await Process.run(
        'ping',
        Platform.isWindows
            ? ['-n', '1', '-w', '2000', host]
            : ['-c', '1', '-W', '2', host],
      ).timeout(const Duration(seconds: 3));
      if (result.exitCode != 0) return null;
      return sanitizePingMs(
        parseIcmpLatencyMs('${result.stdout}\n${result.stderr}'),
      );
    } catch (_) {
      return null;
    }
  }

  /// Nodes to ping. [onlyMissing] skips ids that already have a cache
  /// entry, including a stored timeout (`null`).
  static List<Profile> selectTargets({
    required Iterable<Profile> profiles,
    required Map<String, int?> pings,
    bool onlyMissing = false,
  }) {
    if (!onlyMissing) return List<Profile>.from(profiles);
    return [
      for (final p in profiles)
        if (!pings.containsKey(p.id)) p,
    ];
  }

  Future<void> pingAll(
    List<Profile> profiles, {
    PingMethod method = PingMethod.tcp,
    void Function(String id, int? ms)? onUpdate,
    int concurrency = kPingTcpWorkersInteractive,
  }) async {
    var i = 0;
    Future<void> worker() async {
      while (true) {
        final idx = i++;
        if (idx >= profiles.length) return;
        final p = profiles[idx];
        final ms = await ping(p, method: method);
        onUpdate?.call(p.id, ms);
      }
    }

    final n = concurrency.clamp(1, kPingThroughWorkersInteractive);
    await Future.wait(List.generate(n, (_) => worker()));
  }
}

/// Lowest non-null ping among [eligible] profiles of the current list.
Profile? pickLowestPingProfile({
  required Iterable<Profile> profiles,
  required Map<String, int?> pings,
  required bool Function(Profile) eligible,
}) {
  Profile? best;
  var bestMs = 1 << 30;
  for (final p in profiles) {
    if (!eligible(p)) continue;
    final ms = pings[p.id];
    if (ms == null || ms < 0) continue;
    if (ms < bestMs) {
      bestMs = ms;
      best = p;
    }
  }
  return best;
}

/// True if [candidateMs] is clearly better than a live session's [currentMs].
///
/// TCP connect jitter of a few ms must not steal a working tunnel
/// (1.0.41: VMess 71ms → VLESS gRPC 75ms while Google was already proxied).
bool isMeaningfullyBetterPing(int candidateMs, int currentMs) {
  if (candidateMs < 0 || currentMs < 0) return false;
  if (candidateMs >= currentMs) return false;
  final delta = currentMs - candidateMs;
  return delta >= 40 && candidateMs <= (currentMs * 0.8).round();
}

/// True if [candidateMbps] is clearly faster than the live session.
bool isMeaningfullyBetterSpeed(double candidateMbps, double currentMbps) {
  if (candidateMbps < 0 || currentMbps < 0) return false;
  if (candidateMbps <= currentMbps) return false;
  final delta = candidateMbps - currentMbps;
  return delta >= 2.4 && candidateMbps >= currentMbps * 1.2;
}

/// Highest non-null download speed (Mbit/s) among [eligible] profiles.
Profile? pickHighestSpeedProfile({
  required Iterable<Profile> profiles,
  required Map<String, double?> speeds,
  required bool Function(Profile) eligible,
}) {
  Profile? best;
  var bestMbps = -1.0;
  for (final p in profiles) {
    if (!eligible(p)) continue;
    final mbps = speeds[p.id];
    if (mbps == null || mbps < 0) continue;
    if (mbps > bestMbps) {
      bestMbps = mbps;
      best = p;
    }
  }
  return best;
}
