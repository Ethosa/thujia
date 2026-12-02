import 'dart:convert';
import 'dart:io';

import 'package:vpn_mastery/features/subscription/socks_http_bridge.dart';
import 'package:vpn_mastery/services/local_proxy_auth.dart';
import 'package:vpn_mastery/services/ping_service.dart';
import 'package:vpn_mastery/services/speed_probe.dart';
import 'package:vpn_mastery/services/through_probe_result.dart';

/// HTTP CONNECT through a local HTTP/mixed inbound (Xray `http-in`, sing-box mixed).
///
/// Dart [HttpClient] cannot speak SOCKS5; this path is for HTTP proxies only.
Future<ThroughProbeResult> probeThroughLocalHttp({
  required String url,
  required int listenPort,
  bool measureLatency = true,
  bool measureSpeed = false,
  Duration timeout = const Duration(seconds: 5),
}) async {
  return _probeThroughHttpClient(
    url: url,
    measureLatency: measureLatency,
    measureSpeed: measureSpeed,
    timeout: timeout,
    findProxy: (_) => LocalProxyAuth.httpProxyDirective(listenPort),
  );
}

/// HTTP via the OS default route (live AWG / WireGuard TUN).
Future<ThroughProbeResult> probeThroughDirectHttp({
  required String url,
  bool measureLatency = true,
  bool measureSpeed = false,
  Duration timeout = const Duration(seconds: 8),
}) async {
  return _probeThroughHttpClient(
    url: url,
    measureLatency: measureLatency,
    measureSpeed: measureSpeed,
    timeout: timeout,
    findProxy: (_) => 'DIRECT',
  );
}

/// True when [statusCode] means the through-path reached a real origin.
bool isThroughProbeStatusOk(int statusCode, {String? url}) =>
    url != null && isGenerate204Url(url)
    ? statusCode == 204
    : statusCode >= 200 && statusCode < 400;

/// Prefer HEAD only for empty generate_204-style probes; HTML sites need GET.
bool preferHeadForThroughUrl(String url) {
  final path = (Uri.tryParse(url)?.path ?? '').toLowerCase();
  return path.contains('generate_204') || path.contains('generate204');
}

Future<ThroughProbeResult> _probeThroughHttpClient({
  required String url,
  required bool measureLatency,
  required bool measureSpeed,
  required Duration timeout,
  required String Function(Uri) findProxy,
}) async {
  if (!measureLatency && !measureSpeed) return const ThroughProbeResult();
  final client = HttpClient();
  client.connectionTimeout = timeout;
  client.findProxy = findProxy;
  try {
    int? latencyMs;
    if (measureLatency) {
      // TTFB only — do not download HTML (t.me / Instagram / YouTube).
      if (preferHeadForThroughUrl(url)) {
        latencyMs = await probeHttpStatus(
          client,
          url,
          method: 'HEAD',
          timeout: timeout,
        );
      }
      latencyMs ??= await probeHttpStatus(
        client,
        url,
        method: 'GET',
        timeout: timeout,
      );
      if (latencyMs == null) return const ThroughProbeResult();
      if (!preferHeadForThroughUrl(url)) {
        // User URL may be t.me / a portal page; require a neutral 204 too so
        // "ping" means the node can actually carry a request end to end.
        final verifyTimeout = const Duration(seconds: 3);
        var verified = await probeHttpStatus(
          client,
          kThroughLatencyUrlSecure,
          method: 'HEAD',
          timeout: verifyTimeout,
        );
        // One fallback, not four attempts: dead nodes must not spend the
        // whole batch budget on verification.
        verified ??= await probeHttpStatus(
          client,
          'https://cp.cloudflare.com/generate_204',
          method: 'GET',
          timeout: verifyTimeout,
        );
        if (verified == null) return const ThroughProbeResult();
      }
    }
    double? mbps;
    if (measureSpeed) {
      mbps = await probeDownloadMbps(client);
    }
    return ThroughProbeResult(latencyMs: latencyMs, mbps: mbps);
  } catch (_) {
    return const ThroughProbeResult();
  } finally {
    client.close(force: true);
  }
}

Future<int?> probeHttpStatus(
  HttpClient client,
  String url, {
  required String method,
  required Duration timeout,
}) async {
  try {
    final sw = Stopwatch()..start();
    final req = await client.openUrl(method, Uri.parse(url)).timeout(timeout);
    req.followRedirects = false;
    final res = await req.close().timeout(timeout);
    sw.stop();
    final code = res.statusCode;
    // Abort body download — latency is time-to-status, not full page.
    try {
      (await res.detachSocket().timeout(
        const Duration(milliseconds: 200),
      )).destroy();
    } catch (_) {
      // Connection may already be closed; ignore.
    }
    if (isThroughProbeStatusOk(code, url: url)) {
      // Verified HTTP status through the proxy — not a fake local 1 ms echo.
      return sanitizePingMs(sw.elapsedMilliseconds);
    }
    return null;
  } catch (_) {
    return null;
  }
}

/// Public IP via the OS default route (live TUN when connected), or through
/// the tunnel's local SOCKS5 [socksPort]: on Android this app is excluded
/// from its own VPN, so the default route showed the real IP.
Future<String?> fetchPublicIp({
  Duration timeout = const Duration(seconds: 6),
  int? socksPort,
}) async {
  if (socksPort != null) {
    try {
      return await withSocksHttpBridge(
        socksPort,
        (proxy, auth) =>
            _fetchPublicIp(timeout, 'PROXY 127.0.0.1:$proxy', auth: auth),
      );
    } catch (_) {
      return null;
    }
  }
  return _fetchPublicIp(timeout, 'DIRECT');
}

Future<String?> _fetchPublicIp(
  Duration timeout,
  String route, {
  BridgeAuth? auth,
}) async {
  final client = HttpClient();
  client.connectionTimeout = timeout;
  client.findProxy = (_) => route;
  installBridgeProxyAuth(client, auth);
  try {
    final req = await client
        .getUrl(Uri.parse('https://api.ipify.org'))
        .timeout(timeout);
    final res = await req.close().timeout(timeout);
    if (res.statusCode < 200 || res.statusCode >= 400) return null;
    // No unbounded body read: a stalled or slow-drip peer would keep the
    // "checking exit IP" spinner alive forever.
    final body = (await res.transform(utf8.decoder).join().timeout(timeout))
        .trim();
    if (body.isEmpty || body.length > 64) return null;
    if (body.contains(' ') || body.contains('<')) return null;
    return body;
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

/// Exit IP plus the country Cloudflare reports for it.
class ExitInfo {
  const ExitInfo({required this.ip, this.countryCode});

  final String ip;
  final String? countryCode;
}

/// Cloudflare `/cdn-cgi/trace` is a flat `key=value` body with `ip=` and
/// `loc=` (ISO country). Kept pure so it can be unit-tested.
ExitInfo? parseExitTrace(String body) {
  final map = <String, String>{};
  for (final line in body.split('\n')) {
    final i = line.indexOf('=');
    if (i <= 0) continue;
    map[line.substring(0, i).trim()] = line.substring(i + 1).trim();
  }
  final ip = (map['ip'] ?? '').trim();
  if (ip.isEmpty || ip.length > 64 || ip.contains(' ')) return null;
  final loc = (map['loc'] ?? '').trim().toUpperCase();
  return ExitInfo(ip: ip, countryCode: loc.length == 2 ? loc : null);
}

/// Public IP and its country through the live tunnel. Falls back to ipify
/// when the trace endpoint is blocked, keeping the old IP behaviour.
Future<ExitInfo?> fetchExitInfo({
  Duration timeout = const Duration(seconds: 6),
  int? socksPort,
}) async {
  if (socksPort != null) {
    try {
      final trace = await withSocksHttpBridge(
        socksPort,
        (proxy, auth) =>
            _fetchExitTrace(timeout, 'PROXY 127.0.0.1:$proxy', auth: auth),
      );
      if (trace != null) return trace;
      final ip = await fetchPublicIp(timeout: timeout, socksPort: socksPort);
      return ip == null ? null : ExitInfo(ip: ip);
    } catch (_) {
      return null;
    }
  }
  final trace = await _fetchExitTrace(timeout, 'DIRECT');
  if (trace != null) return trace;
  final ip = await fetchPublicIp(timeout: timeout);
  return ip == null ? null : ExitInfo(ip: ip);
}

Future<ExitInfo?> _fetchExitTrace(
  Duration timeout,
  String route, {
  BridgeAuth? auth,
}) async {
  final client = HttpClient();
  client.connectionTimeout = timeout;
  client.findProxy = (_) => route;
  installBridgeProxyAuth(client, auth);
  try {
    final req = await client
        .getUrl(Uri.parse('https://cloudflare.com/cdn-cgi/trace'))
        .timeout(timeout);
    final res = await req.close().timeout(timeout);
    if (res.statusCode < 200 || res.statusCode >= 400) return null;
    final body = (await res.transform(utf8.decoder).join().timeout(timeout))
        .trim();
    return parseExitTrace(body);
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

Future<double?> probeDownloadMbps(HttpClient client) async {
  try {
    final req = await client
        .getUrl(Uri.parse(SpeedProbe.probeUrl))
        .timeout(const Duration(seconds: 4));
    req.headers.set(HttpHeaders.userAgentHeader, 'ThujiaSpeed/1.0');
    final res = await req.close().timeout(const Duration(seconds: 8));
    if (res.statusCode < 200 || res.statusCode >= 400) return null;
    var total = 0;
    final sw = Stopwatch();
    await for (final chunk in res.timeout(const Duration(seconds: 8))) {
      if (chunk.isEmpty) continue;
      if (!sw.isRunning) sw.start();
      total += chunk.length;
      if (total >= SpeedProbe.probeBytes) break;
    }
    sw.stop();
    return transferMbps(bytes: total, elapsedMs: sw.elapsedMilliseconds);
  } catch (_) {
    return null;
  }
}
