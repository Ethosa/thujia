import 'dart:async';
import 'dart:io';
import 'dart:math';

/// Download-speed probe for servers that already passed ping.
///
/// Only called after a successful latency check (same gate as V2RayNG:
/// failed ping → skip speed). Downloads a fixed CDN payload.
class SpeedProbe {
  /// Full 1 MB URL kept for direct probes; through-ping uses [probeBytes].
  static const testUrl =
      'https://speed.cloudflare.com/__down?bytes=1048576';
  static const probeBytes = 1048576;
  static const probeUrl =
      'https://speed.cloudflare.com/__down?bytes=$probeBytes';
  static const maxBytes = 1048576;
  static const _timeout = Duration(seconds: 10);

  /// Megabits per second, or null on failure.
  Future<double?> measureDownload() async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 4)
      ..idleTimeout = const Duration(seconds: 8)
      ..badCertificateCallback = (_, _, _) => true;
    try {
      final req = await client
          .getUrl(Uri.parse(testUrl))
          .timeout(const Duration(seconds: 4));
      req.headers.set(HttpHeaders.userAgentHeader, 'ThujiaSpeed/1.0');
      final resp = await req.close().timeout(_timeout);
      if (resp.statusCode < 200 || resp.statusCode >= 400) return null;
      var total = 0;
      final sw = Stopwatch();
      await for (final chunk in resp.timeout(_timeout)) {
        if (chunk.isEmpty) continue;
        if (!sw.isRunning) sw.start();
        total += chunk.length;
        if (total >= maxBytes) break;
      }
      sw.stop();
      return transferMbps(bytes: total, elapsedMs: sw.elapsedMilliseconds);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> measureForIds(
    List<String> ids, {
    required void Function(String id, double? mbps) onUpdate,
    int concurrency = 2,
  }) async {
    if (ids.isEmpty) return;
    var i = 0;
    Future<void> worker() async {
      while (true) {
        final idx = i++;
        if (idx >= ids.length) return;
        final id = ids[idx];
        final mbps = await measureDownload();
        onUpdate(id, mbps);
      }
    }

    final n = min(concurrency, ids.length).clamp(1, 3);
    await Future.wait(List.generate(n, (_) => worker()));
  }
}

/// Megabits/s from payload size and transfer time after the first body byte.
double? transferMbps({required int bytes, required int elapsedMs}) {
  if (bytes < 8 * 1024 || elapsedMs < 1) return null;
  return (bytes * 8) / (elapsedMs / 1000.0) / 1e6;
}

String formatMbps(double mbps) {
  if (mbps >= 10) return mbps.toStringAsFixed(0);
  return mbps.toStringAsFixed(1);
}
