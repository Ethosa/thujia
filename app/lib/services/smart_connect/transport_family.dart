import 'package:vpn_mastery/models/profile.dart';

/// Coarse transport buckets used by Smart Connect scoring.
enum TransportFamily {
  /// Hysteria2, TUIC, Naive QUIC, TrustTunnel H3, WireGuard / AWG.
  udpFast,

  /// TLS / REALITY / H2 camouflage on VLESS-family, Naive H2, TrustTunnel H2.
  httpsCamo,

  /// WebSocket, gRPC, xHTTP.
  wsGrpc,

  other,
}

extension TransportFamilyX on TransportFamily {
  String get wireName => name;

  static TransportFamily fromWire(String? raw) {
    for (final e in TransportFamily.values) {
      if (e.name == raw) return e;
    }
    return TransportFamily.other;
  }
}

bool profileHasReality(Profile profile) {
  final tls = profile.outbound['tls'];
  if (tls is Map) {
    final reality = tls['reality'];
    if (reality is Map && reality['enabled'] == true) return true;
  }
  return profile.securityLabel == 'REALITY';
}

TransportFamily transportFamilyOf(Profile profile) {
  switch (profile.protocol) {
    case ProxyProtocol.hysteria2:
    case ProxyProtocol.tuic:
    case ProxyProtocol.wireguard:
    case ProxyProtocol.awg:
    case ProxyProtocol.qwdtt:
    case ProxyProtocol.csqtt:
    case ProxyProtocol.olcrtc:
      return TransportFamily.udpFast;
    case ProxyProtocol.naive:
      return profile.outbound['quic'] == true
          ? TransportFamily.udpFast
          : TransportFamily.httpsCamo;
    case ProxyProtocol.mieru:
      return TransportFamily.httpsCamo;
    case ProxyProtocol.trusttunnel:
      return profile.streamTransport == 'h3'
          ? TransportFamily.udpFast
          : TransportFamily.httpsCamo;
    case ProxyProtocol.vless:
    case ProxyProtocol.vmess:
    case ProxyProtocol.trojan:
    case ProxyProtocol.shadowsocks:
    case ProxyProtocol.anytls:
      final stream = profile.streamTransport;
      if (stream == 'ws' ||
          stream == 'grpc' ||
          stream == 'xhttp' ||
          stream == 'httpupgrade' ||
          stream == 'splithttp') {
        return TransportFamily.wsGrpc;
      }
      return TransportFamily.httpsCamo;
    default:
      return TransportFamily.other;
  }
}
