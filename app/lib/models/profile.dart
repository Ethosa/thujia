import 'package:vpn_mastery/utils/country_code.dart';

enum ProxyProtocol {
  vless,
  vmess,
  trojan,
  shadowsocks,
  socks5,
  httpProxy,
  wireguard,
  hysteria2,
  naive,
  anytls,
  tuic,
  awg,
  trusttunnel,
  olcrtc,
  qwdtt,
  csqtt,
  openflux,
  mieru,
  mtproto,
  panelInbound,
  unknown,
}

extension ProxyProtocolX on ProxyProtocol {
  String get label => switch (this) {
    ProxyProtocol.vless => 'VLESS',
    ProxyProtocol.vmess => 'VMess',
    ProxyProtocol.trojan => 'Trojan',
    ProxyProtocol.shadowsocks => 'Shadowsocks',
    ProxyProtocol.socks5 => 'SOCKS5',
    ProxyProtocol.httpProxy => 'HTTP CONNECT',
    ProxyProtocol.wireguard => 'WireGuard',
    ProxyProtocol.hysteria2 => 'Hysteria2',
    ProxyProtocol.naive => 'Naive',
    ProxyProtocol.anytls => 'AnyTLS',
    ProxyProtocol.tuic => 'TUIC',
    ProxyProtocol.awg => 'AWG',
    ProxyProtocol.trusttunnel => 'TrustTunnel',
    ProxyProtocol.olcrtc => 'OLCRTC',
    ProxyProtocol.qwdtt => 'QWDTT',
    ProxyProtocol.csqtt => 'CSQTT',
    ProxyProtocol.openflux => 'OpenFlux',
    ProxyProtocol.mieru => 'Mieru',
    ProxyProtocol.mtproto => 'MTProto',
    ProxyProtocol.panelInbound => 'Panel inbound',
    ProxyProtocol.unknown => 'Unknown',
  };

  /// Sidecar engines shown with a test badge. Smart Connect includes them.
  bool get isExperimental => switch (this) {
    ProxyProtocol.awg ||
    ProxyProtocol.olcrtc ||
    ProxyProtocol.mieru ||
    ProxyProtocol.qwdtt ||
    ProxyProtocol.csqtt ||
    ProxyProtocol.openflux => true,
    _ => false,
  };
}

class Profile {
  Profile({
    required this.id,
    required this.name,
    required this.protocol,
    required this.server,
    required this.serverPort,
    required this.outbound,
    this.rawUri,
  });

  final String id;
  final String name;
  final ProxyProtocol protocol;
  final String server;
  final int serverPort;
  final Map<String, dynamic> outbound;
  final String? rawUri;

  String? get countryCode => CountryCode.fromName(name);

  String get transportLabel {
    if (protocol == ProxyProtocol.naive) {
      return outbound['quic'] == true ? 'QUIC' : 'H2';
    }
    if (protocol == ProxyProtocol.anytls) return 'TLS';
    if (protocol == ProxyProtocol.tuic) return 'QUIC';
    if (protocol == ProxyProtocol.trusttunnel) {
      return '${outbound['upstream_protocol'] ?? 'http2'}'.toLowerCase() ==
              'http3'
          ? 'H3'
          : 'H2';
    }
    if (protocol == ProxyProtocol.olcrtc) {
      final t = '${outbound['transport'] ?? ''}'.toLowerCase();
      if (t.isNotEmpty) return t;
    }
    final transport = outbound['transport'];
    if (transport is Map) {
      final type = '${transport['type'] ?? ''}'.toLowerCase();
      if (type.isNotEmpty && type != 'tcp') return type.toUpperCase();
    }
    final network = '${outbound['network'] ?? ''}'.toLowerCase();
    if (network.isNotEmpty && network != 'tcp') return network.toUpperCase();
    return 'TCP';
  }

  /// Wire stream type: `tcp`, `grpc`, `xhttp`, `ws`, …
  String get streamTransport {
    if (protocol == ProxyProtocol.naive) {
      return outbound['quic'] == true ? 'quic' : 'h2';
    }
    if (protocol == ProxyProtocol.trusttunnel) {
      return '${outbound['upstream_protocol'] ?? 'http2'}'.toLowerCase() ==
              'http3'
          ? 'h3'
          : 'h2';
    }
    if (protocol == ProxyProtocol.olcrtc) {
      final t = '${outbound['transport'] ?? ''}'.toLowerCase();
      if (t.isNotEmpty) return t;
    }
    final transport = outbound['transport'];
    if (transport is Map) {
      final type = '${transport['type'] ?? ''}'.trim().toLowerCase();
      if (type.isNotEmpty) return type;
    }
    final network = '${outbound['network'] ?? ''}'.trim().toLowerCase();
    if (network.isNotEmpty) return network;
    return 'tcp';
  }

  /// VLESS/VMess/Trojan/SS without WS/gRPC/xHTTP — often a weak desktop path.
  bool get isPlainTcpProxy {
    switch (protocol) {
      case ProxyProtocol.vless:
      case ProxyProtocol.vmess:
      case ProxyProtocol.trojan:
      case ProxyProtocol.shadowsocks:
        final t = streamTransport;
        return t.isEmpty || t == 'tcp';
      default:
        return false;
    }
  }

  String get securityLabel {
    final tls = outbound['tls'];
    if (tls is Map && tls['enabled'] == true) {
      final reality = tls['reality'];
      if (reality is Map && reality['enabled'] == true) return 'REALITY';
      return 'TLS';
    }
    if (protocol == ProxyProtocol.shadowsocks) {
      return '${outbound['method'] ?? 'SS'}';
    }
    if (protocol == ProxyProtocol.wireguard) return 'WG';
    if (protocol == ProxyProtocol.hysteria2) return 'HY2';
    if (protocol == ProxyProtocol.naive) return 'TLS';
    if (protocol == ProxyProtocol.anytls) return 'TLS';
    if (protocol == ProxyProtocol.tuic) return 'QUIC';
    if (protocol == ProxyProtocol.trusttunnel) return 'TLS';
    if (protocol == ProxyProtocol.olcrtc) {
      return '${outbound['provider'] ?? 'olc'}'.toUpperCase();
    }
    if (protocol == ProxyProtocol.mieru) {
      return '${outbound['transport'] ?? 'TCP'}'.toUpperCase();
    }
    if (protocol == ProxyProtocol.csqtt || protocol == ProxyProtocol.qwdtt) {
      return 'TURN';
    }
    if (protocol == ProxyProtocol.openflux) return 'DIRECT';
    if (protocol == ProxyProtocol.mtproto) return 'TG';
    if (protocol == ProxyProtocol.panelInbound) {
      return '${outbound['panel_protocol'] ?? 'inbound'}'.toUpperCase();
    }
    return 'none';
  }

  /// Rich one-line context for lists: protocol · transport · security · host:port
  String get detailLine =>
      '${protocol.label} · $transportLabel · $securityLabel · $server:$serverPort';

  String get subtitle => detailLine;

  /// Stable across subscription refreshes so selection, favorites, and the
  /// live tunnel stay on the same node. Remarks (`#name`) and raw-link
  /// formatting change on every update and must not mint a new id.
  String get identityKey {
    String pick(String key) => '${outbound[key] ?? ''}'.trim();
    final transport = outbound['transport'];
    var path = '';
    var hostHeader = '';
    var service = '';
    if (transport is Map) {
      path = '${transport['path'] ?? ''}'.trim();
      hostHeader = '${transport['host'] ?? ''}'.trim();
      service = '${transport['service_name'] ?? ''}'.trim();
    }
    final tls = outbound['tls'];
    var sni = '';
    if (tls is Map) sni = '${tls['server_name'] ?? ''}'.trim();
    final secret = [
      pick('uuid'),
      pick('password'),
      pick('username'),
      pick('method'),
      pick('peer_public_key'),
      pick('peer'),
      pick('private_key'),
      pick('hashes'),
      pick('secret'),
      pick('context'),
    ].join('|');
    return 'n:${protocol.name}|${server.trim().toLowerCase()}|$serverPort|'
        '$streamTransport|$path|$hostHeader|$service|$sni|$secret';
  }

  Profile withId(String id) {
    if (id == this.id) return this;
    return Profile(
      id: id,
      name: name,
      protocol: protocol,
      server: server,
      serverPort: serverPort,
      outbound: outbound,
      rawUri: rawUri,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'protocol': protocol.name,
    'server': server,
    'serverPort': serverPort,
    'outbound': outbound,
    'rawUri': rawUri,
  };

  factory Profile.fromJson(Map<String, dynamic> json) => Profile(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? '',
    protocol: ProxyProtocol.values.firstWhere(
      (e) => e.name == json['protocol'],
      orElse: () => ProxyProtocol.unknown,
    ),
    server: json['server'] as String? ?? '',
    serverPort: (json['serverPort'] as num?)?.toInt() ?? 0,
    outbound: json['outbound'] is Map
        ? Map<String, dynamic>.from(json['outbound'] as Map)
        : <String, dynamic>{},
    rawUri: json['rawUri'] as String?,
  );
}

/// Keep previous UUIDs when the same node comes back from a refresh.
List<Profile> retainProfileIds(List<Profile> previous, List<Profile> incoming) {
  if (previous.isEmpty || incoming.isEmpty) return incoming;
  final unused = <String, List<String>>{};
  for (final p in previous) {
    unused.putIfAbsent(p.identityKey, () => []).add(p.id);
  }
  return incoming.map((p) {
    final ids = unused[p.identityKey];
    if (ids == null || ids.isEmpty) return p;
    return p.withId(ids.removeAt(0));
  }).toList();
}
