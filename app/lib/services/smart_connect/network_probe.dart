import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:vpn_mastery/services/smart_connect/captive.dart';
import 'package:vpn_mastery/services/smart_connect/network_condition.dart';

class NetworkProbe {
  static const gstatic204 = 'http://connectivitycheck.gstatic.com/generate_204';
  static const appleCaptive = 'http://captive.apple.com/hotspot-detect.html';
  static const https204 = 'https://www.gstatic.com/generate_204';

  Future<NetworkCondition> probe({
    HttpClient? client,
    Duration budget = const Duration(seconds: 2),
    bool quick = false,
  }) async {
    final sw = Stopwatch()..start();
    final owned = client == null;
    final timeout = quick
        ? const Duration(milliseconds: 500)
        : const Duration(milliseconds: 900);
    final http =
        client ??
        (HttpClient()
          ..connectionTimeout = timeout
          ..idleTimeout = timeout);

    try {
      final first = await _httpProbe(http, gstatic204, timeout);
      if (first.verdict == CaptiveVerdict.captive) {
        return const NetworkCondition(captive: true, reachable: true);
      }

      var reachable = first.verdict == CaptiveVerdict.open;
      if (quick) {
        return NetworkCondition(captive: false, reachable: reachable);
      }
      if (!reachable && sw.elapsed < budget) {
        final apple = await _httpProbe(http, appleCaptive, timeout);
        if (apple.verdict == CaptiveVerdict.captive) {
          return const NetworkCondition(captive: true, reachable: true);
        }
        reachable = apple.verdict == CaptiveVerdict.open;
      }

      var dpiLikely = false;
      var udpBlocked = false;
      if (reachable && sw.elapsed < budget) {
        final httpsOk = await _httpsOk(http, https204);
        dpiLikely = !httpsOk;
      }
      if (sw.elapsed < budget) {
        final tcp = await _tcpOk('1.1.1.1', 443);
        final udp = await _udpDnsOk();
        if (tcp && !udp) udpBlocked = true;
        if (!reachable) reachable = tcp;
      }

      return NetworkCondition(
        captive: false,
        udpBlocked: udpBlocked,
        dpiLikely: dpiLikely,
        reachable: reachable,
      );
    } finally {
      if (owned) http.close(force: true);
    }
  }

  Future<({CaptiveVerdict verdict, int status})> _httpProbe(
    HttpClient http,
    String url,
    Duration timeout,
  ) async {
    try {
      final req = await http.getUrl(Uri.parse(url)).timeout(timeout);
      req.followRedirects = false;
      final resp = await req.close().timeout(timeout);
      final chunks = await resp.fold<List<int>>(
        <int>[],
        (a, b) => a..addAll(b),
      );
      final body = utf8.decode(chunks, allowMalformed: true);
      return (
        verdict: interpretCaptiveResponse(
          status: resp.statusCode,
          body: body,
          url: url,
        ),
        status: resp.statusCode,
      );
    } catch (_) {
      return (verdict: CaptiveVerdict.unknown, status: 0);
    }
  }

  Future<bool> _httpsOk(HttpClient http, String url) async {
    try {
      final req = await http
          .headUrl(Uri.parse(url))
          .timeout(const Duration(milliseconds: 900));
      req.followRedirects = false;
      final resp = await req.close().timeout(const Duration(milliseconds: 900));
      return resp.statusCode == 204 ||
          (resp.statusCode >= 200 && resp.statusCode < 400);
    } catch (_) {
      return false;
    }
  }

  Future<bool> _tcpOk(String host, int port) async {
    try {
      final socket = await Socket.connect(
        host,
        port,
        timeout: const Duration(milliseconds: 700),
      );
      socket.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _udpDnsOk() async {
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.send(_dnsQuery('example.com'), InternetAddress('1.1.1.1'), 53);
      await for (final event in socket.timeout(
        const Duration(milliseconds: 500),
        onTimeout: (sink) => sink.close(),
      )) {
        if (event == RawSocketEvent.read) {
          final dg = socket.receive();
          if (dg != null && dg.data.length >= 12) return true;
        }
      }
      return false;
    } catch (_) {
      return false;
    } finally {
      socket?.close();
    }
  }
}

Uint8List _dnsQuery(String name) {
  final labels = name.split('.');
  final builder = BytesBuilder();
  builder.add([
    0x12,
    0x34,
    0x01,
    0x00,
    0x00,
    0x01,
    0x00,
    0x00,
    0x00,
    0x00,
    0x00,
    0x00,
  ]);
  for (final label in labels) {
    final bytes = ascii.encode(label);
    builder.addByte(bytes.length);
    builder.add(bytes);
  }
  builder.addByte(0);
  builder.add([0x00, 0x01, 0x00, 0x01]);
  return builder.toBytes();
}
