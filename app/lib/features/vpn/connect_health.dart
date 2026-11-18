/// Detects real tunnel traffic from shared diag logs.
///
/// Native `connected` only means TUN is up. UI must wait for app DNS or a
/// proxy outbound that is not the node host itself.
class ConnectHealth {
  ConnectHealth._();

  /// Slice [logs] after the last [marker], then look for healthy traffic.
  static bool hasHealthyTrafficAfterMarker(
    String logs, {
    required String marker,
    required String proxyHost,
  }) {
    if (marker.isEmpty) {
      return hasHealthyTraffic(logs, proxyHost: proxyHost);
    }
    final idx = logs.lastIndexOf(marker);
    final slice = idx >= 0 ? logs.substring(idx) : '';
    return hasHealthyTraffic(slice, proxyHost: proxyHost);
  }

  static bool hasHealthyTraffic(String logs, {required String proxyHost}) {
    if (_hasPacketEofFailure(logs)) return false;
    if (_hasProxyTcpOutbound(logs, proxyHost: proxyHost)) return true;
    if (_hasAppDnsExchange(logs, proxyHost: proxyHost)) return true;
    if (_hasXrayAccess(logs, proxyHost: proxyHost)) return true;
    return false;
  }

  static bool _hasProxyTcpOutbound(String logs, {required String proxyHost}) {
    final re = RegExp(
      r'outbound/\w+\[proxy\].*outbound connection to\s+(\S+)',
      caseSensitive: false,
    );
    for (final m in re.allMatches(logs)) {
      final dest = (m.group(1) ?? '').toLowerCase();
      if (dest.isEmpty) continue;
      if (_isProxyHost(dest, proxyHost)) continue;
      return true;
    }
    return false;
  }

  static bool _hasPacketEofFailure(String logs) {
    final lower = logs.toLowerCase();
    return lower.contains('packet connection') && lower.contains('eof');
  }

  static bool _hasAppDnsExchange(String logs, {required String proxyHost}) {
    final re = RegExp(
      r'dns:\s*exchanged\s+([^\s.]+(?:\.[^\s.]+)*)',
      caseSensitive: false,
    );
    for (final m in re.allMatches(logs)) {
      final host = (m.group(1) ?? '').toLowerCase();
      if (host.isEmpty) continue;
      if (_isProxyHost(host, proxyHost)) continue;
      if (host == '8.8.8.8' || host == '1.1.1.1') continue;
      return true;
    }
    return false;
  }

  /// libXray access log, tailed into DiagLog (`accepted tcp:host:port`).
  static bool _hasXrayAccess(String logs, {required String proxyHost}) {
    final re = RegExp(
      r'accepted (?:tcp|udp):([^\s:]+):(\d+)',
      caseSensitive: false,
    );
    for (final m in re.allMatches(logs)) {
      final host = (m.group(1) ?? '').toLowerCase();
      final port = m.group(2) ?? '';
      if (host.isEmpty) continue;
      if (_isProxyHost(host, proxyHost)) continue;
      // SOCKS handshake to the inbound itself is not app traffic.
      if (host == '127.0.0.1' && port == '10808') continue;
      return true;
    }
    return false;
  }

  static bool _isProxyHost(String host, String proxyHost) {
    if (proxyHost.isEmpty) return false;
    final p = proxyHost.toLowerCase();
    final h = host.toLowerCase().split(':').first;
    return h == p || h.endsWith('.$p');
  }
}
