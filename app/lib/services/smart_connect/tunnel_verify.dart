import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:vpn_mastery/features/vpn/core_router.dart';
import 'package:vpn_mastery/features/vpn/csqtt_config.dart';
import 'package:vpn_mastery/features/vpn/openflux_config.dart';
import 'package:vpn_mastery/features/vpn/singbox_config.dart';
import 'package:vpn_mastery/features/vpn/trusttunnel_config.dart';
import 'package:vpn_mastery/features/vpn/xray_config.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/services/local_proxy_auth.dart';
import 'package:vpn_mastery/services/smart_connect/captive.dart';
import 'package:vpn_mastery/services/speed_probe.dart';

/// HTTPS generate_204 through SOCKS — same path real apps use (TLS).
/// Plain HTTP:80 can succeed while HTTPS browsing is dead.
const kSmartVerifyUrl = 'https://www.gstatic.com/generate_204';

/// Second host so one CDN quirk cannot green-light a dead tunnel.
const kSmartVerifyUrlAlt = 'https://connectivitycheck.gstatic.com/generate_204';

Duration get kSmartVerifyTimeout => Platform.isWindows
    ? const Duration(seconds: 6)
    : const Duration(seconds: 4);

int get kSmartVerifyAttempts => Platform.isWindows ? 3 : 3;

class TunnelVerifyResult {
  const TunnelVerifyResult({required this.ok, this.error});

  final bool ok;
  final String? error;

  /// SOCKS accepted but HTTP through the tunnel never answered.
  bool get isSoftPass => ok && error == 'http-timeout-after-socks';
}

/// Outcome of smart-connect tunnel verification for honest UI copy.
enum SmartVerifyOutcome {
  /// HTTP through SOCKS succeeded — safe to say traffic goes through.
  verified,

  /// TUN is up but traffic was not proven (verify off or soft-pass).
  tunUpOnly,

  /// Verify ran and failed.
  failed,
}

/// Local SOCKS that carries real tunneled traffic, or null if we must not probe.
///
/// Android TrustTunnel is TUN-only (no [listener.socks] in the INI). Claiming
/// :10813 there made smart verify always fail after a working TUN came up.
int? liveSocksPort(VpnCoreId core, Profile profile) {
  return switch (core) {
    VpnCoreId.xray => XrayConfigBuilder.socksListenPort,
    VpnCoreId.olcrtc => 10809,
    VpnCoreId.mieru => 10811,
    VpnCoreId.qwdtt => 10812,
    VpnCoreId.csqtt => CsqttConfigBuilder.socksPort,
    VpnCoreId.openflux => OpenfluxConfigBuilder.socksPort,
    VpnCoreId.mihomo => 10813,
    VpnCoreId.singbox =>
      !isDesktopHost && SingboxConfigBuilder.androidUsesHevSocks(profile)
          ? SingboxConfigBuilder.socksListenPort
          : SingboxConfigBuilder.mixedListenPort,
    VpnCoreId.amneziaWg || VpnCoreId.telegram => null,
    VpnCoreId.trusttunnel =>
      isDesktopHost ? TrustTunnelConfigBuilder.socksListenPort : null,
  };
}

/// Cores that own the OS default route and have no local SOCKS for verify.
bool isTunOnlyLiveCore(VpnCoreId core) {
  if (Platform.isIOS || Platform.isMacOS) return true;
  return core == VpnCoreId.amneziaWg ||
      (core == VpnCoreId.trusttunnel && !isDesktopHost);
}

/// HTTP CONNECT inbound on the live core (Xray http-in / sing-box mixed).
int? liveHttpPort(VpnCoreId core, Profile profile) {
  return switch (core) {
    VpnCoreId.xray => XrayConfigBuilder.httpListenPort,
    VpnCoreId.singbox =>
      !isDesktopHost && SingboxConfigBuilder.androidUsesHevSocks(profile)
          ? null
          : SingboxConfigBuilder.mixedListenPort,
    _ => null,
  };
}

/// Alternate SOCKS/RPC for through-probes so they do not collide with a live tunnel.
int probeSocksPort(VpnCoreId core) {
  return switch (core) {
    VpnCoreId.olcrtc => 10829,
    VpnCoreId.mieru => 10821,
    VpnCoreId.qwdtt => 10822,
    VpnCoreId.csqtt => CsqttConfigBuilder.probeSocksBasePort,
    VpnCoreId.openflux => OpenfluxConfigBuilder.probeSocksBasePort,
    VpnCoreId.trusttunnel || VpnCoreId.mihomo => 10823,
    VpnCoreId.xray => 10828,
    VpnCoreId.singbox => 10830,
    VpnCoreId.amneziaWg || VpnCoreId.telegram => 10821,
  };
}

/// Mieru RPC must also move when probing beside a live client.
const int kMieruProbeRpcPort = 8970;

/// HEAD/GET generate_204 through a live SOCKS5 inbound.
///
/// Requires a real HTTP status (204 for generate_204) and RTT that cannot be
/// a local SOCKS echo. Soft-pass (SOCKS up, no HTTP) never counts as verified.
Future<TunnelVerifyResult> verifyTunnelThroughSocks({
  required String proxyHost,
  required int proxyPort,
  String url = kSmartVerifyUrl,
  Duration? timeout,
  int? attempts,
  bool? acceptSocksWithoutHttp,
  bool requireBothUrls = false,
}) async {
  final wait = timeout ?? kSmartVerifyTimeout;
  final tries = attempts ?? kSmartVerifyAttempts;
  final softPass = acceptSocksWithoutHttp ?? false;
  // Dual-host when requested: one CDN quirk must not green-light a dead tunnel.
  final urls = requireBothUrls
      ? <String>[url, if (url != kSmartVerifyUrlAlt) kSmartVerifyUrlAlt]
      : <String>[url];

  Object? last;
  var socksTcpOk = false;
  for (final probeUrl in urls) {
    var urlOk = false;
    for (var i = 0; i < tries; i++) {
      try {
        final ms = await socks5HttpLatencyMs(
          proxyHost: proxyHost,
          proxyPort: proxyPort,
          url: probeUrl,
          timeout: wait,
        );
        if (ms != null) {
          urlOk = true;
          break;
        }
        last = 'http through socks failed';
      } catch (e) {
        last = e;
        if (_isHttpTimeoutAfterSocks(e)) socksTcpOk = true;
      }
      if (i + 1 < tries) {
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
    }
    if (!urlOk) {
      if (softPass && socksTcpOk) {
        return TunnelVerifyResult(ok: true, error: 'http-timeout-after-socks');
      }
      return TunnelVerifyResult(ok: false, error: last?.toString());
    }
  }
  return const TunnelVerifyResult(ok: true);
}

bool _isHttpTimeoutAfterSocks(Object e) {
  if (e is! TimeoutException) return false;
  final msg = e.message ?? e.toString();
  return msg.contains('http');
}

Future<bool> socks5HttpHead({
  required String proxyHost,
  required int proxyPort,
  required String url,
  required Duration timeout,
}) async {
  final ms = await socks5HttpLatencyMs(
    proxyHost: proxyHost,
    proxyPort: proxyPort,
    url: url,
    timeout: timeout,
  );
  return ms != null;
}

/// Same as [socks5HttpHead] but returns RTT in milliseconds.
Future<int?> socks5HttpLatencyMs({
  required String proxyHost,
  required int proxyPort,
  required String url,
  required Duration timeout,
}) async {
  final uri = Uri.parse(url);
  if (uri.host.isEmpty) throw StateError('bad verify url');
  var ms = await socks5HttpRequestMs(
    proxyHost: proxyHost,
    proxyPort: proxyPort,
    url: url,
    timeout: timeout,
    method: 'HEAD',
  );
  ms ??= await socks5HttpRequestMs(
    proxyHost: proxyHost,
    proxyPort: proxyPort,
    url: url,
    timeout: timeout,
    method: 'GET',
  );
  return ms;
}

Future<int?> socks5HttpRequestMs({
  required String proxyHost,
  required int proxyPort,
  required String url,
  required Duration timeout,
  required String method,
}) async {
  final uri = Uri.parse(url);
  final host = uri.host;
  if (host.isEmpty) return null;
  final port = uri.hasPort ? uri.port : (uri.scheme == 'https' ? 443 : 80);
  final sw = Stopwatch()..start();
  var sock = await RawSocket.connect(proxyHost, proxyPort, timeout: timeout);
  sock.readEventsEnabled = true;
  sock.writeEventsEnabled = false;
  try {
    if (!await _socks5Auth(sock, timeout)) return null;
    final name = utf8.encode(host);
    if (name.length > 255) return null;
    await _writeAll(sock, [
      0x05,
      0x01,
      0x00,
      0x03,
      name.length,
      ...name,
      (port >> 8) & 0xff,
      port & 0xff,
    ], timeout);
    final reply = await _readExact(sock, 4, timeout);
    if (reply[0] != 0x05 || reply[1] != 0x00) return null;
    await _skipBindAddr(sock, reply[3], timeout);
    if (uri.scheme == 'https') {
      sock = await RawSecureSocket.secure(sock, host: host);
    }
    final path = uri.hasQuery ? '${uri.path}?${uri.query}' : uri.path;
    await _writeAll(
      sock,
      utf8.encode(
        '$method ${path.isEmpty ? '/' : path} HTTP/1.1\r\n'
        'Host: ${uri.host}\r\n'
        'Connection: close\r\n'
        '\r\n',
      ),
      timeout,
    );
    final head = utf8.decode(
      await _readUntil(sock, const [13, 10, 13, 10], timeout),
      allowMalformed: true,
    );
    sw.stop();
    final line = head.split('\r\n').first;
    final parts = line.split(' ');
    if (parts.length < 2) return null;
    final status = int.tryParse(parts[1]);
    if (status == null) return null;
    if (isCaptiveHtml(status, '')) return null;
    final pathLower = (uri.path).toLowerCase();
    final wants204 =
        pathLower.contains('generate_204') || pathLower.contains('generate204');
    // generate_204 must be 204 — 200/3xx often means captive or a dead path.
    if (wants204) {
      if (status != 204) return null;
    } else if (status < 200 || status >= 400) {
      return null;
    }
    return sw.elapsedMilliseconds;
  } on TimeoutException {
    rethrow;
  } catch (_) {
    return null;
  } finally {
    sock.close();
  }
}

/// Download [SpeedProbe.probeUrl] through SOCKS5 (sidecar / live SOCKS).
/// Method negotiation (+ RFC 1929 when the live inbound asks for it).
Future<bool> _socks5Auth(RawSocket sock, Duration timeout) async {
  final auth = LocalProxyAuth.current;
  await _writeAll(sock, socks5Greeting(auth), timeout);
  final greet = await _readExact(sock, 2, timeout);
  if (greet[0] != 0x05) return false;
  if (greet[1] == 0x00) return true;
  if (greet[1] != 0x02 || auth == null) return false;
  await _writeAll(sock, socks5UserPassRequest(auth), timeout);
  final ok = await _readExact(sock, 2, timeout);
  return ok[1] == 0x00;
}

Future<double?> socks5HttpDownloadMbps({
  required String proxyHost,
  required int proxyPort,
  Duration timeout = const Duration(seconds: 8),
}) async {
  final uri = Uri.parse(SpeedProbe.probeUrl);
  final host = uri.host;
  final port = uri.hasPort ? uri.port : 443;
  var sock = await RawSocket.connect(proxyHost, proxyPort, timeout: timeout);
  sock.readEventsEnabled = true;
  sock.writeEventsEnabled = false;
  try {
    if (!await _socks5Auth(sock, timeout)) return null;
    final name = utf8.encode(host);
    await _writeAll(sock, [
      0x05,
      0x01,
      0x00,
      0x03,
      name.length,
      ...name,
      (port >> 8) & 0xff,
      port & 0xff,
    ], timeout);
    final reply = await _readExact(sock, 4, timeout);
    if (reply[0] != 0x05 || reply[1] != 0x00) return null;
    await _skipBindAddr(sock, reply[3], timeout);
    sock = await RawSecureSocket.secure(sock, host: host);
    final path = uri.hasQuery ? '${uri.path}?${uri.query}' : uri.path;
    await _writeAll(
      sock,
      utf8.encode(
        'GET ${path.isEmpty ? '/' : path} HTTP/1.1\r\n'
        'Host: ${uri.host}\r\n'
        'User-Agent: ThujiaSpeed/1.0\r\n'
        'Connection: close\r\n'
        '\r\n',
      ),
      timeout,
    );
    final headBytes = await _readUntil(sock, const [13, 10, 13, 10], timeout);
    final split = _indexOf(headBytes, const [13, 10, 13, 10]);
    if (split < 0) return null;
    final head = utf8.decode(headBytes.sublist(0, split), allowMalformed: true);
    final line = head.split('\r\n').first;
    final statusParts = line.split(' ');
    if (statusParts.length < 2) return null;
    final status = int.tryParse(statusParts[1]);
    if (status == null || status < 200 || status >= 400) return null;
    var total = headBytes.length - split - 4;
    final sw = Stopwatch()..start();
    final deadline = DateTime.now().add(timeout);
    while (total < SpeedProbe.probeBytes && DateTime.now().isBefore(deadline)) {
      final chunk = sock.read(8192);
      if (chunk != null && chunk.isNotEmpty) {
        total += chunk.length;
        continue;
      }
      await Future<void>.delayed(const Duration(milliseconds: 4));
    }
    sw.stop();
    return transferMbps(bytes: total, elapsedMs: sw.elapsedMilliseconds);
  } catch (_) {
    return null;
  } finally {
    sock.close();
  }
}

Future<void> _skipBindAddr(RawSocket sock, int atyp, Duration timeout) async {
  switch (atyp) {
    case 0x01:
      await _readExact(sock, 4 + 2, timeout);
    case 0x04:
      await _readExact(sock, 16 + 2, timeout);
    case 0x03:
      final len = (await _readExact(sock, 1, timeout))[0];
      await _readExact(sock, len + 2, timeout);
    default:
      throw StateError('socks atyp=$atyp');
  }
}

Future<void> _writeAll(RawSocket sock, List<int> data, Duration timeout) async {
  final bytes = data is Uint8List ? data : Uint8List.fromList(data);
  var off = 0;
  final sw = Stopwatch()..start();
  while (off < bytes.length) {
    final n = sock.write(bytes, off);
    if (n > 0) {
      off += n;
      continue;
    }
    if (sw.elapsed > timeout) throw TimeoutException('socks write');
    await Future<void>.delayed(const Duration(milliseconds: 4));
  }
}

Future<Uint8List> _readExact(RawSocket sock, int n, Duration timeout) async {
  final out = BytesBuilder(copy: false);
  final sw = Stopwatch()..start();
  while (out.length < n) {
    final chunk = sock.read(n - out.length);
    if (chunk != null && chunk.isNotEmpty) {
      out.add(chunk);
      continue;
    }
    if (sw.elapsed > timeout) throw TimeoutException('socks read');
    await Future<void>.delayed(const Duration(milliseconds: 4));
  }
  return out.takeBytes();
}

Future<Uint8List> _readUntil(
  RawSocket sock,
  List<int> mark,
  Duration timeout,
) async {
  final out = BytesBuilder(copy: false);
  final sw = Stopwatch()..start();
  while (true) {
    final chunk = sock.read(256);
    if (chunk != null && chunk.isNotEmpty) {
      out.add(chunk);
      if (out.length > 16384) throw StateError('http head too large');
      final bytes = out.toBytes();
      if (_indexOf(bytes, mark) >= 0) return bytes;
    } else if (sw.elapsed > timeout) {
      throw TimeoutException('http read');
    } else {
      await Future<void>.delayed(const Duration(milliseconds: 4));
    }
  }
}

int _indexOf(List<int> data, List<int> mark) {
  if (mark.isEmpty || data.length < mark.length) return -1;
  for (var i = 0; i <= data.length - mark.length; i++) {
    var ok = true;
    for (var j = 0; j < mark.length; j++) {
      if (data[i + j] != mark[j]) {
        ok = false;
        break;
      }
    }
    if (ok) return i;
  }
  return -1;
}
