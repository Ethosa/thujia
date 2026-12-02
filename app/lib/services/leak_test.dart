import 'dart:convert';
import 'dart:io';

import 'package:vpn_mastery/features/subscription/socks_http_bridge.dart';
import 'package:vpn_mastery/services/through_http_probe.dart';

/// Overall trust verdict for the current tunnel.
enum LeakVerdict { ok, warning, risk, unavailable }

class LeakCheckResult {
  const LeakCheckResult({
    required this.verdict,
    this.vpnIp,
    this.realIp,
    this.exitCountry,
    this.expectedCountry,
    this.dnsResolver,
    this.realDnsResolver,
    this.ipv6,
    this.error,
    this.warnings = const [],
    this.checkedThroughSocks = false,
    this.directIsTunnel = false,
  });

  final LeakVerdict verdict;
  final String? vpnIp;
  final String? realIp;
  final String? exitCountry;
  final String? expectedCountry;
  final String? dnsResolver;
  final String? realDnsResolver;
  final String? ipv6;
  final String? error;
  final List<String> warnings;

  /// True when the probe used the live local SOCKS inbound. On Android this
  /// app is excluded from its own VPN, so a direct request is the real ISP.
  final bool checkedThroughSocks;

  /// True for TUN-only cores (AWG / TrustTunnel): "direct" is the tunnel and
  /// there is no way to read the real ISP IP from inside this app.
  final bool directIsTunnel;

  bool get canCompareRealIp =>
      checkedThroughSocks && realIp != null && vpnIp != null;
}

/// Verifies the live path, not just the node: exit IP, country, DNS resolver
/// and IPv6. Runs HTTP through the tunnel's local SOCKS inbound when one
/// exists; TUN-only cores use the OS route directly.
Future<LeakCheckResult> runLeakCheck({
  required int? socksPort,
  required bool directIsTunnel,
  String? expectedCountry,
  bool ipv6Enabled = false,
  Duration timeout = const Duration(seconds: 8),
}) async {
  final viaSocks = socksPort != null;
  // A dead local inbound used to leave the sheet on an endless spinner. Fail
  // in two seconds instead of paying the full HTTP timeout six times.
  if (viaSocks) {
    try {
      final probe = await Socket.connect(
        InternetAddress.loopbackIPv4,
        socksPort,
        timeout: const Duration(seconds: 2),
      );
      probe.destroy();
    } catch (_) {
      return LeakCheckResult(
        verdict: LeakVerdict.unavailable,
        error: 'socks-unavailable',
        expectedCountry: expectedCountry,
        checkedThroughSocks: true,
        directIsTunnel: directIsTunnel,
      );
    }
  }
  // Independent checks run together; a sequential chain could take 40 s on a
  // slow dead resolver. Each future has its own timeout, and the whole batch
  // has a hard cap so the UI can never spin forever.
  final results =
      await Future.wait<Object?>([
        fetchPublicIp(timeout: timeout, socksPort: socksPort),
        viaSocks
            ? fetchPublicIp(
                timeout: const Duration(seconds: 6),
                socksPort: null,
              )
            : Future<String?>.value(null),
        _fetchText(
          'https://cloudflare.com/cdn-cgi/trace',
          socksPort: socksPort,
          timeout: timeout,
        ),
        _dnsResolver(socksPort: socksPort, timeout: timeout),
        viaSocks
            ? _dnsResolver(socksPort: null, timeout: timeout)
            : Future<String?>.value(null),
        _fetchIpv6(socksPort: socksPort, timeout: timeout),
      ]).timeout(
        timeout + const Duration(seconds: 3),
        onTimeout: () => const <Object?>[],
      );
  if (results.length < 6) {
    return LeakCheckResult(
      verdict: LeakVerdict.unavailable,
      error: 'timeout',
      expectedCountry: expectedCountry,
      checkedThroughSocks: viaSocks,
      directIsTunnel: directIsTunnel,
    );
  }
  final vpnIp = results[0] as String?;
  if (vpnIp == null) {
    return LeakCheckResult(
      verdict: LeakVerdict.unavailable,
      error: 'vpn-ip-unavailable',
      expectedCountry: expectedCountry,
      checkedThroughSocks: viaSocks,
      directIsTunnel: directIsTunnel,
    );
  }
  final realIp = results[1] as String?;
  final traceMap = _traceMap(results[2] as String?);
  final exitCountry = (traceMap['loc'] ?? '').trim().isEmpty
      ? null
      : traceMap['loc']!.trim().toUpperCase();
  final dnsResolver = results[3] as String?;
  final realDnsResolver = results[4] as String?;
  final ipv6 = results[5] as String?;

  final warnings = <String>[];
  if (realIp != null && realIp == vpnIp) {
    return LeakCheckResult(
      verdict: LeakVerdict.risk,
      vpnIp: vpnIp,
      realIp: realIp,
      exitCountry: exitCountry,
      expectedCountry: expectedCountry,
      dnsResolver: dnsResolver,
      realDnsResolver: realDnsResolver,
      ipv6: ipv6,
      warnings: const ['same-ip'],
      checkedThroughSocks: viaSocks,
      directIsTunnel: directIsTunnel,
    );
  }
  final expected = (expectedCountry ?? '').trim().toUpperCase();
  if (expected.isNotEmpty &&
      exitCountry != null &&
      exitCountry.isNotEmpty &&
      exitCountry != expected) {
    warnings.add('country-mismatch');
  }
  if (ipv6 != null && !ipv6Enabled) warnings.add('ipv6-reachable');
  if (dnsResolver != null &&
      realDnsResolver != null &&
      dnsResolver == realDnsResolver) {
    warnings.add('dns-same');
  }

  return LeakCheckResult(
    verdict: warnings.isEmpty ? LeakVerdict.ok : LeakVerdict.warning,
    vpnIp: vpnIp,
    realIp: realIp,
    exitCountry: exitCountry,
    expectedCountry: expectedCountry,
    dnsResolver: dnsResolver,
    realDnsResolver: realDnsResolver,
    ipv6: ipv6,
    warnings: warnings,
    checkedThroughSocks: viaSocks,
    directIsTunnel: directIsTunnel,
  );
}

Future<String?> _fetchText(
  String url, {
  required int? socksPort,
  required Duration timeout,
}) async {
  Future<String?> run(String route, {BridgeAuth? auth}) async {
    final client = HttpClient();
    client.connectionTimeout = timeout;
    client.findProxy = (_) => route;
    installBridgeProxyAuth(client, auth);
    try {
      final req = await client.getUrl(Uri.parse(url)).timeout(timeout);
      req.followRedirects = true;
      req.headers.set(HttpHeaders.userAgentHeader, 'ThujiaLeak/1.0');
      final res = await req.close().timeout(timeout);
      if (res.statusCode < 200 || res.statusCode >= 400) return null;
      final body = await res.transform(utf8.decoder).join().timeout(timeout);
      return body.length > 65536 ? body.substring(0, 65536) : body;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  if (socksPort == null) return run('DIRECT');
  try {
    return await withSocksHttpBridge(
      socksPort,
      (proxy, auth) => run('PROXY 127.0.0.1:$proxy', auth: auth),
    );
  } catch (_) {
    return null;
  }
}

Map<String, String> _traceMap(String? raw) {
  if (raw == null || raw.isEmpty) return const {};
  final out = <String, String>{};
  for (final line in raw.split('\n')) {
    final i = line.indexOf('=');
    if (i <= 0) continue;
    out[line.substring(0, i).trim()] = line.substring(i + 1).trim();
  }
  return out;
}

Future<String?> _dnsResolver({
  required int? socksPort,
  required Duration timeout,
}) async {
  // Ask both providers at once. Sequential fallbacks doubled the worst-case
  // wait and made a healthy tunnel look "still checking".
  final bodies = await Future.wait<String?>([
    _fetchText(
      'https://edns.ip-api.com/json',
      socksPort: socksPort,
      timeout: timeout,
    ),
    _fetchText(
      'https://test.nextdns.io',
      socksPort: socksPort,
      timeout: timeout,
    ),
  ]);
  final edns = _jsonMap(bodies[0]);
  final dns = edns?['dns'];
  if (dns is Map) {
    final ip = '${dns['ip'] ?? dns['resolver'] ?? ''}'.trim();
    if (ip.isNotEmpty) return ip;
  }
  final next = _jsonMap(bodies[1]);
  for (final key in const ['resolver', 'srcIP', 'dns']) {
    final v = '${next?[key] ?? ''}'.trim();
    if (v.isNotEmpty && v != 'null') return v;
  }
  return null;
}

Map<String, dynamic>? _jsonMap(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
  } catch (_) {
    return null;
  }
}

Future<String?> _fetchIpv6({
  required int? socksPort,
  required Duration timeout,
}) async {
  // Two independent v6 endpoints in parallel: a blocked AAAA on one must not
  // add another full timeout before the other one answers.
  final bodies = await Future.wait<String?>([
    for (final url in const ['https://api6.ipify.org', 'https://v6.ident.me'])
      _fetchText(url, socksPort: socksPort, timeout: timeout),
  ]);
  for (final raw in bodies) {
    final body = raw?.trim();
    if (body != null &&
        body.contains(':') &&
        body.length <= 64 &&
        !body.contains(' ') &&
        !body.contains('<')) {
      return body;
    }
  }
  return null;
}
