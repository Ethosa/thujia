import 'package:vpn_mastery/models/profile.dart';

/// Official TrustTunnel client INI/TOML consumed by libtrusttunnel_android.
class TrustTunnelConfigBuilder {
  static const socksListenHost = '127.0.0.1';
  static const socksListenPort = 10817;

  static String build(
    Profile profile, {
    bool windowsSocks = false,
    int socksPort = socksListenPort,
  }) {
    final ob = profile.outbound;
    final hostname = '${ob['hostname'] ?? profile.server}'.trim();
    final addresses = _stringList(ob['addresses']);
    if (hostname.isEmpty || addresses.isEmpty) {
      throw StateError('TrustTunnel profile missing hostname/addresses');
    }
    final username = '${ob['username'] ?? ''}';
    final password = '${ob['password'] ?? ''}';
    if (username.isEmpty || password.isEmpty) {
      throw StateError('TrustTunnel profile missing credentials');
    }
    final protocol = '${ob['upstream_protocol'] ?? 'http2'}';
    final name = _escape('${ob['name'] ?? profile.name}');
    final pem = '${ob['certificate_pem'] ?? ''}';
    final dns = _stringList(ob['dns_upstreams']);
    final sni = '${ob['custom_sni'] ?? ''}';
    final clientRandom = '${ob['client_random'] ?? ''}';
    // TLV defaults has_ipv6=true even for IPv4 hostnames. Honor then gets a
    // ULA + 2000::/3 TUN and the native pinger dies (1.0.30: Permission denied).
    final hasIpv6 = ob['has_ipv6'] == true && addresses.any(_looksIpv6);
    final skip = ob['skip_verification'] == true;
    final antiDpi = ob['anti_dpi'] == true;

    final buf = StringBuffer()
      ..writeln('loglevel = "info"')
      ..writeln('vpn_mode = "general"')
      ..writeln('killswitch_enabled = false')
      ..writeln('post_quantum_group_enabled = false')
      ..writeln('exclusions = []')
      ..writeln()
      ..writeln('[endpoint]')
      ..writeln('hostname = ${_quote(hostname)}')
      ..writeln('addresses = ${_quoteList(addresses.map(_ensurePort))}')
      ..writeln('has_ipv6 = $hasIpv6')
      ..writeln('username = ${_quote(username)}')
      ..writeln('password = ${_quote(password)}')
      ..writeln('client_random = ${_quote(clientRandom)}')
      ..writeln('custom_sni = ${_quote(sni)}')
      ..writeln('skip_verification = $skip');
    if (pem.contains('\n')) {
      buf.writeln('certificate = """$pem"""');
    } else {
      buf.writeln('certificate = ${_quote(pem)}');
    }
    buf
      ..writeln('upstream_protocol = ${_quote(protocol == 'http3' ? 'http3' : 'http2')}')
      ..writeln('upstream_fallback_protocol = ""')
      ..writeln('anti_dpi = $antiDpi')
      // Java TUN builder reads this list. Native DNS proxy on this AAR
      // still logs "User DNS servers empty" and dies on fake-ip 198.18.53.53.
      ..writeln(
        'dns_upstreams = ${_quoteList(dns.isEmpty ? const ['1.1.1.1', '8.8.8.8'] : dns)}',
      )
      ..writeln('name = ${_quote(name)}');
    if (windowsSocks) {
      buf
        ..writeln()
        ..writeln('[listener.socks]')
        ..writeln(
          'address = ${_quote('$socksListenHost:$socksPort')}',
        );
    } else {
      buf
        ..writeln()
        ..writeln('[listener.tun]')
        ..writeln(
          'included_routes = ${_quoteList(hasIpv6 ? const ['0.0.0.0/0', '2000::/3'] : const ['0.0.0.0/0'])}',
        )
        ..writeln(
          'excluded_routes = ${_quoteList(const [
            '10.0.0.0/8',
            '172.16.0.0/12',
            '192.168.0.0/16',
            '224.0.0.0/3',
          ])}',
        )
        ..writeln('mtu_size = 1350');
    }
    return buf.toString();
  }

  /// Flat outbound schema used by sing-box-extended (`type: trusttunnel`).
  /// The native INI above stays for the desktop sidecar.
  static Map<String, dynamic> outbound(Profile profile) {
    final ob = profile.outbound;
    final hostname = '${ob['hostname'] ?? profile.server}'.trim();
    final addresses = _stringList(ob['addresses']);
    if (hostname.isEmpty || addresses.isEmpty) {
      throw StateError('TrustTunnel profile missing hostname/addresses');
    }
    final username = '${ob['username'] ?? ''}';
    final password = '${ob['password'] ?? ''}';
    if (username.isEmpty || password.isEmpty) {
      throw StateError('TrustTunnel profile missing credentials');
    }
    final split = _splitAddress(_ensurePort(addresses.first));
    final sni = '${ob['custom_sni'] ?? ''}'.trim();
    final tls = <String, dynamic>{
      'enabled': true,
      'server_name': sni.isNotEmpty ? sni : hostname,
    };
    if (ob['skip_verification'] == true) tls['insecure'] = true;
    final pem = '${ob['certificate_pem'] ?? ''}'.trim();
    if (pem.isNotEmpty) tls['certificate'] = [pem];
    final protocol = '${ob['upstream_protocol'] ?? 'http2'}'.trim().toLowerCase();
    return {
      'type': 'trusttunnel',
      'server': split.$1,
      'server_port': split.$2,
      'username': username,
      'password': password,
      'tls': tls,
      if (protocol == 'http3') 'quic': true,
      // The mobile hev path is TCP-only; keep the outbound honest.
      'network': ['tcp'],
    };
  }

  static (String, int) _splitAddress(String address) {
    final a = address.trim();
    if (a.startsWith('[')) {
      final end = a.indexOf(']');
      if (end > 0) {
        final host = a.substring(1, end);
        final rest = a.substring(end + 1);
        final port = rest.startsWith(':')
            ? int.tryParse(rest.substring(1))
            : null;
        return (host, port ?? 443);
      }
    }
    final colon = a.lastIndexOf(':');
    if (colon > 0) {
      final port = int.tryParse(a.substring(colon + 1));
      if (port != null) return (a.substring(0, colon), port);
    }
    return (a, 443);
  }

  static String redact(String ini) {
    return ini
        .replaceAllMapped(
          RegExp(r'^(password\s*=\s*)".*"', multiLine: true),
          (m) => '${m[1]}"***"',
        )
        .replaceAllMapped(
          RegExp(r'^(username\s*=\s*)".*"', multiLine: true),
          (m) => '${m[1]}"***"',
        );
  }

  static List<String> _stringList(dynamic raw) {
    if (raw is List) {
      return raw.map((e) => '$e'.trim()).where((e) => e.isNotEmpty).toList();
    }
    if (raw is String && raw.trim().isNotEmpty) return [raw.trim()];
    return const [];
  }

  static bool _looksIpv6(String address) {
    final a = address.trim();
    if (a.startsWith('[')) return true;
    final host = a.contains('%') ? a.split('%').first : a;
    final colon = host.lastIndexOf(':');
    if (colon <= 0) return host.contains(':');
    final maybePort = host.substring(colon + 1);
    if (int.tryParse(maybePort) != null && host.indexOf(':') == colon) {
      return false;
    }
    return host.contains(':');
  }

  static String _ensurePort(String address) {
    final a = address.trim();
    if (a.startsWith('[')) {
      if (a.contains(']:')) return a;
      return '$a:443';
    }
    if (a.contains(':')) return a;
    return '$a:443';
  }

  static String _quote(String value) {
    return '"${value.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';
  }

  static String _quoteList(Iterable<String> items) {
    return '[${items.map(_quote).join(', ')}]';
  }

  static String _escape(String input) {
    return input.replaceAll('\n', ' ').trim();
  }
}
