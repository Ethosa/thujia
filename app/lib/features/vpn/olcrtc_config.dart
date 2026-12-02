import 'dart:convert';

import 'package:vpn_mastery/features/subscription/olcrtc_uri.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/app_bypass.dart';
import 'package:vpn_mastery/services/geo_route.dart';
import 'package:vpn_mastery/services/local_proxy_auth.dart';
import 'package:vpn_mastery/services/tun_tech_options.dart';

/// JSON payload consumed by isolated `:olcrtc` (gomobile Runtime + hev).
class OlcrtcConfigBuilder {
  static const socksPort = 10809;

  static String build(
    Profile profile, {
    AppBypassMode bypassMode = AppBypassMode.off,
    List<String> bypassPackages = const [],
    TunTechOptions tech = const TunTechOptions(),
    RoutePolicy? route,
    int socksListenPort = socksPort,
  }) {
    if (!OlcrtcUri.isConnectable(profile)) {
      throw StateError('olcRTC profile missing provider/transport/room/key');
    }
    final policy =
        route ?? RoutePolicy(bypassMode: bypassMode, packages: bypassPackages);
    final ob = profile.outbound;
    return jsonEncode({
      'provider': '${ob['provider']}'.trim().toLowerCase(),
      'transport': '${ob['transport']}'.trim().toLowerCase(),
      'room': '${ob['room']}'.trim(),
      'key': '${ob['key']}'.trim(),
      'channel': '${ob['channel'] ?? ''}'.trim(),
      'token': '${ob['token'] ?? ''}'.trim(),
      'dns': _dns('${ob['dns'] ?? ''}'),
      'socks_port': socksListenPort,
      if (LocalProxyAuth.current != null)
        '_thujia_socks_auth': {
          'username': LocalProxyAuth.current!.username,
          'password': LocalProxyAuth.current!.password,
        },
      'vp8_fps': _int(ob['vp8_fps'], 30),
      'vp8_batch': _int(ob['vp8_batch'], 64),
      'sei_fps': _int(ob['sei_fps'], 30),
      'sei_batch': _int(ob['sei_batch'], 64),
      'sei_frag': _int(ob['sei_frag'], 900),
      'sei_ack_ms': _int(ob['sei_ack_ms'], 2000),
      'video_w': _int(ob['video_w'], 1920),
      'video_h': _int(ob['video_h'], 1080),
      'video_fps': _int(ob['video_fps'], 30),
      'video_codec': '${ob['video_codec'] ?? 'qrcode'}',
      'video_qr_size': _int(ob['video_qr_size'], 0),
      'video_qr_recovery': '${ob['video_qr_recovery'] ?? 'low'}',
      'video_tile_module': _int(ob['video_tile_module'], 4),
      'video_tile_rs': _int(ob['video_tile_rs'], 0),
      if (policy.bypassMode != AppBypassMode.off && policy.packages.isNotEmpty)
        '_thujia_bypass': {
          'mode': policy.bypassMode.name,
          'packages': policy.packages,
        },
      '_thujia_tun': {'mtu': tech.mtu},
      '_thujia_route': policy.toMeta(),
      if (tech.verboseLogs) '_thujia_trace': true,
    });
  }

  /// YAML for the official `olcrtc <config.yaml>` CLI (Windows sidecar).
  static String toCliYaml(String connectJson) {
    final m = jsonDecode(connectJson);
    if (m is! Map) {
      throw StateError('olcRTC config is not JSON');
    }
    String q(Object? v) => jsonEncode('${v ?? ''}');
    final provider = '${m['provider'] ?? ''}'.trim().toLowerCase();
    final transport = '${m['transport'] ?? 'vp8channel'}'.trim().toLowerCase();
    final room = '${m['room'] ?? ''}'.trim();
    final key = '${m['key'] ?? ''}'.trim();
    final channel = '${m['channel'] ?? ''}'.trim();
    final token = '${m['token'] ?? ''}'.trim();
    final dns = _dns('${m['dns'] ?? ''}');
    final port = m['socks_port'] is int
        ? m['socks_port'] as int
        : int.tryParse('${m['socks_port'] ?? ''}') ?? socksPort;
    final buf = StringBuffer()
      ..writeln('mode: cnc')
      ..writeln('auth:')
      ..writeln('  provider: ${q(provider)}');
    if (token.isNotEmpty) {
      buf.writeln('  token: ${q(token)}');
    }
    buf
      ..writeln('room:')
      ..writeln('  id: ${q(room)}');
    if (channel.isNotEmpty) {
      buf.writeln('  channel: ${q(channel)}');
    }
    buf
      ..writeln('crypto:')
      ..writeln('  key: ${q(key)}')
      ..writeln('net:')
      ..writeln('  transport: ${q(transport)}')
      ..writeln('  dns: ${q(dns)}')
      ..writeln('socks:')
      ..writeln('  host: "127.0.0.1"')
      ..writeln('  port: $port');
    final auth = LocalProxyAuth.current;
    if (auth != null) {
      buf
        ..writeln('  user: ${q(auth.username)}')
        ..writeln('  pass: ${q(auth.password)}');
    }
    if (transport == 'vp8channel') {
      buf
        ..writeln('vp8:')
        ..writeln('  fps: ${_int(m['vp8_fps'], 30)}')
        ..writeln('  batch_size: ${_int(m['vp8_batch'], 64)}');
    } else if (transport == 'seichannel') {
      buf
        ..writeln('sei:')
        ..writeln('  fps: ${_int(m['sei_fps'], 30)}')
        ..writeln('  batch_size: ${_int(m['sei_batch'], 64)}')
        ..writeln('  fragment_size: ${_int(m['sei_frag'], 900)}')
        ..writeln('  ack_timeout_ms: ${_int(m['sei_ack_ms'], 2000)}');
    } else if (transport == 'videochannel') {
      buf
        ..writeln('video:')
        ..writeln('  width: ${_int(m['video_w'], 1920)}')
        ..writeln('  height: ${_int(m['video_h'], 1080)}')
        ..writeln('  fps: ${_int(m['video_fps'], 30)}')
        ..writeln('  codec: ${q(m['video_codec'] ?? 'qrcode')}')
        ..writeln('  qr_size: ${_int(m['video_qr_size'], 0)}')
        ..writeln('  qr_recovery: ${q(m['video_qr_recovery'] ?? 'low')}')
        ..writeln('  tile_module: ${_int(m['video_tile_module'], 4)}')
        ..writeln('  tile_rs: ${_int(m['video_tile_rs'], 0)}');
    }
    buf.writeln('debug: false');
    return buf.toString();
  }

  static String redact(String json) {
    return json
        .replaceAllMapped(
          RegExp(r'("key"\s*:\s*")[^"]*(")'),
          (m) => '${m[1]}***${m[2]}',
        )
        .replaceAllMapped(
          RegExp(r'("(?:password|token)"\s*:\s*")[^"]*(")'),
          (m) => '${m[1]}***${m[2]}',
        );
  }

  static String _dns(String raw) {
    final v = raw.trim();
    if (v.isEmpty) return '1.1.1.1:53';
    if (v.contains(':')) return v;
    return '$v:53';
  }

  static int _int(dynamic raw, int fallback) {
    if (raw is int) return raw;
    return int.tryParse('$raw') ?? fallback;
  }
}
