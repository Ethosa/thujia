import 'package:vpn_mastery/models/profile.dart';

/// lucx-ui / qWDTT share links.
class QwdttUri {
  static Profile? parseShareLink(String raw, {required String id}) {
    final text = raw.trim();
    final lower = text.toLowerCase();
    if (lower.startsWith('qwdtt://')) return _qwdtt(text, id: id);
    if (lower.startsWith('wdtt://')) return _wdtt(text, id: id);
    return null;
  }

  static bool isConnectable(Profile profile) {
    if (profile.protocol != ProxyProtocol.qwdtt) return false;
    final ob = profile.outbound;
    final peer = '${ob['peer'] ?? ''}'.trim();
    final hashes = '${ob['hashes'] ?? ''}'.trim();
    final pass = '${ob['password'] ?? ''}'.trim();
    return peer.contains(':') && hashes.isNotEmpty && pass.isNotEmpty;
  }

  static Profile? _qwdtt(String raw, {required String id}) {
    final uri = Uri.tryParse(raw);
    if (uri == null) return null;
    final q = uri.queryParameters;
    final peer = (q['peer'] ?? '').trim();
    final hashes = (q['hashes'] ?? q['vk'] ?? q['vkHashes'] ?? '').trim();
    final pass = (q['pass'] ?? q['password'] ?? '').trim();
    final workers = int.tryParse(q['workers'] ?? q['n'] ?? '') ?? 16;
    if (peer.isEmpty || hashes.isEmpty || pass.isEmpty) return null;
    final hostPort = peer.split(':');
    final host = hostPort.first;
    final port = hostPort.length > 1 ? int.tryParse(hostPort.last) ?? 56000 : 56000;
    final name = uri.fragment.isNotEmpty
        ? Uri.decodeComponent(uri.fragment)
        : (q['name'] ?? 'qWDTT $host');
    return Profile(
      id: id,
      name: name,
      protocol: ProxyProtocol.qwdtt,
      server: host,
      serverPort: port,
      outbound: {
        'type': 'qwdtt',
        'peer': peer,
        'hashes': hashes,
        'password': pass,
        'workers': workers,
      },
      rawUri: raw,
    );
  }

  /// `wdtt://IP:dtls:wg:local:password:vk_hash`
  static Profile? _wdtt(String raw, {required String id}) {
    final body = raw.substring('wdtt://'.length);
    final parts = body.split(':');
    if (parts.length < 6) return null;
    final ip = parts[0].trim();
    final dtls = int.tryParse(parts[1]) ?? 0;
    final pass = parts[4];
    final hash = parts.sublist(5).join(':').trim();
    if (ip.isEmpty || dtls == 0 || pass.isEmpty || hash.isEmpty) return null;
    return Profile(
      id: id,
      name: 'qWDTT $ip',
      protocol: ProxyProtocol.qwdtt,
      server: ip,
      serverPort: dtls,
      outbound: {
        'type': 'qwdtt',
        'peer': '$ip:$dtls',
        'hashes': hash,
        'password': pass,
        'workers': 16,
      },
      rawUri: raw,
    );
  }
}
