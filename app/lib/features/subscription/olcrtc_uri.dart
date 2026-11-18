import 'package:vpn_mastery/models/profile.dart';

/// Compact `olcrtc://` share-link parser.
///
/// Format (https://github.com/openlibrecommunity/olcrtc/blob/master/docs/uri.md):
/// `olcrtc://<Provider>?<Transport><k=v&k=v>@<RoomID>#<Key>$<Comment>`
class OlcrtcUri {
  static const providers = {
    'jitsi',
    'telemost',
    'wbstream',
    'jazz',
    'none',
  };

  static const transports = {
    'datachannel',
    'vp8channel',
    'seichannel',
    'videochannel',
  };

  static Profile? parseShareLink(String raw, {required String id}) {
    final text = raw.trim();
    if (!text.toLowerCase().startsWith('olcrtc://')) return null;
    final body = text.substring(9);
    final q = body.indexOf('?');
    if (q <= 0) return null;

    final provider = _decode(body.substring(0, q)).toLowerCase();
    if (provider.isEmpty) return null;

    final rest = body.substring(q + 1);
    final at = rest.indexOf('@');
    if (at <= 0) return null;

    var transportAndPayload = rest.substring(0, at);
    final afterAt = rest.substring(at + 1);
    final payload = <String, String>{};
    var transport = transportAndPayload;
    final lt = transportAndPayload.indexOf('<');
    if (lt >= 0) {
      transport = transportAndPayload.substring(0, lt);
      final gt = transportAndPayload.lastIndexOf('>');
      if (gt <= lt) return null;
      payload.addAll(_parsePayload(transportAndPayload.substring(lt + 1, gt)));
    }
    transport = _decode(transport).toLowerCase();
    if (transport.isEmpty) return null;

    String room;
    String key = '';
    String comment = '';
    final hash = afterAt.indexOf('#');
    if (hash < 0) {
      room = _decode(afterAt);
    } else {
      room = _decode(afterAt.substring(0, hash));
      final afterHash = afterAt.substring(hash + 1);
      final dollar = afterHash.indexOf(r'$');
      if (dollar < 0) {
        key = _decode(afterHash);
      } else {
        key = _decode(afterHash.substring(0, dollar));
        comment = _decode(afterHash.substring(dollar + 1)).trim();
      }
    }
    room = room.trim();
    key = key.trim();
    if (room.isEmpty) return null;

    final hostPort = _hostPortFromRoom(room);
    final name = comment.isNotEmpty
        ? comment
        : 'OLCRTC $provider ${hostPort.$1}';

    return Profile(
      id: id,
      name: name,
      protocol: ProxyProtocol.olcrtc,
      server: hostPort.$1,
      serverPort: hostPort.$2,
      outbound: {
        'type': 'olcrtc',
        'provider': provider,
        'transport': transport,
        'room': room,
        'key': key,
        'channel': payload['channel'] ?? '',
        'token': payload['token'] ?? '',
        'dns': payload['dns'] ?? '1.1.1.1:53',
        'vp8_fps': _int(payload['vp8-fps'], 30),
        'vp8_batch': _int(payload['vp8-batch'], 64),
        'sei_fps': _int(payload['fps'], 30),
        'sei_batch': _int(payload['batch'], 64),
        'sei_frag': _int(payload['frag'], 900),
        'sei_ack_ms': _int(payload['ack-ms'], 2000),
        'video_w': _int(payload['video-w'], 1920),
        'video_h': _int(payload['video-h'], 1080),
        'video_fps': _int(payload['video-fps'], 30),
        'video_codec': payload['video-codec'] ?? 'qrcode',
        'video_qr_size': _int(payload['video-qr-size'], 0),
        'video_qr_recovery': payload['video-qr-recovery'] ?? 'low',
        'video_tile_module': _int(payload['video-tile-module'], 4),
        'video_tile_rs': _int(payload['video-tile-rs'], 0),
        'comment': comment,
      },
      rawUri: text,
    );
  }

  static bool isConnectable(Profile profile) {
    if (profile.protocol != ProxyProtocol.olcrtc) return false;
    final ob = profile.outbound;
    final provider = '${ob['provider'] ?? ''}'.trim().toLowerCase();
    final transport = '${ob['transport'] ?? ''}'.trim().toLowerCase();
    final room = '${ob['room'] ?? ''}'.trim();
    final key = '${ob['key'] ?? ''}'.trim();
    if (!providers.contains(provider)) return false;
    if (!transports.contains(transport)) return false;
    if (provider != 'none' && room.isEmpty) return false;
    return isValidKey(key);
  }

  static bool isValidKey(String key) {
    final hex = key.trim();
    if (hex.length != 64) return false;
    return RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(hex);
  }

  static Map<String, String> _parsePayload(String raw) {
    final out = <String, String>{};
    for (final part in raw.split('&')) {
      final p = part.trim();
      if (p.isEmpty) continue;
      final eq = p.indexOf('=');
      if (eq <= 0) continue;
      out[_decode(p.substring(0, eq))] = _decode(p.substring(eq + 1));
    }
    return out;
  }

  static (String, int) _hostPortFromRoom(String room) {
    final text = room.trim();
    final uri = Uri.tryParse(
      text.contains('://') ? text : 'https://$text',
    );
    if (uri != null && uri.host.isNotEmpty) {
      final port = uri.hasPort
          ? uri.port
          : (uri.scheme == 'http' ? 80 : 443);
      return (uri.host, port);
    }
    return (text, 443);
  }

  static int _int(String? raw, int fallback) {
    return int.tryParse('${raw ?? ''}'.trim()) ?? fallback;
  }

  static String _decode(String raw) {
    try {
      return Uri.decodeComponent(raw);
    } catch (_) {
      return raw;
    }
  }
}
