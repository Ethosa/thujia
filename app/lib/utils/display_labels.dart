import 'package:vpn_mastery/l10n/app_strings.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/utils/country_code.dart';

/// Display helpers. Does not change stored subscription or node names.
abstract final class DisplayLabels {
  static bool looksLikeHost(String name) {
    final n = name.trim();
    if (n.isEmpty) return true;
    if (n.contains('://')) return true;
    if (n.contains(' ')) return false;
    if (!n.contains('.')) return false;
    return n.length >= 6;
  }

  static String subscription(String? name, AppStrings t) {
    final n = name?.trim() ?? '';
    if (n.isEmpty || looksLikeHost(n)) return t.mySubscription;
    return n;
  }

  /// Raw host/URL to show as secondary text, or null when the name is already friendly.
  static String? subscriptionDetail(String? name) {
    final n = name?.trim() ?? '';
    if (n.isEmpty || !looksLikeHost(n)) return null;
    return n;
  }

  /// Subscription remark without a duplicate flag. Keeps names like `VLESS | TCP`.
  static String node(
    Profile p, {
    String unnamed = 'Server',
  }) {
    final title = CountryCode.displayTitle(p.name).trim();
    if (title.isNotEmpty) return title;
    final raw = p.name.trim();
    return raw.isEmpty ? unnamed : raw;
  }

  /// True when [text] is an IP, domain, or the node hostname.
  static bool isAddressLabel(String text, {String? server}) {
    final n = text.trim();
    if (looksLikeHost(n)) return true;
    final host = server?.trim() ?? '';
    return host.isNotEmpty && n.contains(host);
  }

  /// Pretty transport badge (TCP, gRPC, WS, …). Always set when known.
  static String transportBadge(Profile p) => prettyTransport(p.transportLabel);

  /// Transport when it is not the default TCP, otherwise null.
  static String? transport(Profile p) {
    final tr = p.transportLabel.trim();
    if (tr.isEmpty) return null;
    if (tr.toUpperCase() == 'TCP') return null;
    return prettyTransport(tr);
  }

  /// Table badge: `raw`, `xhttp`, `grpc`, `ws`, …
  static String tableTransport(Profile p) => prettyTableTransport(p.streamTransport);

  /// `TLS` / `reality`, or null when the node has neither.
  static String? tableTls(Profile p) {
    final tls = p.outbound['tls'];
    if (tls is Map) {
      if (tls['enabled'] == false) return null;
      if (tls['enabled'] == true) {
        final reality = tls['reality'];
        if (reality is Map && reality['enabled'] == true) return 'reality';
        return 'TLS';
      }
    }
    return switch (p.protocol) {
      ProxyProtocol.naive ||
      ProxyProtocol.trusttunnel ||
      ProxyProtocol.hysteria2 =>
        'TLS',
      _ => null,
    };
  }

  static String prettyTableTransport(String raw) {
    switch (raw.trim().toLowerCase()) {
      case 'tcp':
      case 'raw':
        return 'raw';
      case 'grpc':
        return 'grpc';
      case 'xhttp':
        return 'xhttp';
      case 'ws':
      case 'websocket':
        return 'ws';
      case 'httpupgrade':
        return 'httpupgrade';
      case 'splithttp':
        return 'splithttp';
      case 'h2':
      case 'http2':
        return 'h2';
      case 'h3':
      case 'http3':
        return 'h3';
      case 'quic':
        return 'quic';
      case 'udp':
        return 'udp';
      case 'kcp':
      case 'mkcp':
        return 'kcp';
      default:
        final t = raw.trim().toLowerCase();
        return t.isEmpty ? 'raw' : t;
    }
  }

  static String prettyTransport(String raw) {
    switch (raw.trim().toLowerCase()) {
      case 'grpc':
        return 'gRPC';
      case 'ws':
      case 'websocket':
        return 'WS';
      case 'httpupgrade':
        return 'HTTPUpgrade';
      case 'splithttp':
        return 'SplitHTTP';
      case 'xhttp':
        return 'XHTTP';
      case 'h2':
      case 'http2':
        return 'H2';
      case 'h3':
      case 'http3':
        return 'H3';
      case 'quic':
        return 'QUIC';
      case 'tcp':
        return 'TCP';
      case 'udp':
        return 'UDP';
      case 'kcp':
      case 'mkcp':
        return 'KCP';
      default:
        final t = raw.trim();
        return t.isEmpty ? 'TCP' : t.toUpperCase();
    }
  }
}
