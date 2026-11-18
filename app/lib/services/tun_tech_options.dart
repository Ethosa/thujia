/// User-tunable tunnel / DNS knobs (sing-box + Xray hev path).
enum TunStackPreference { gvisor, system, mixed }

extension TunStackPreferenceX on TunStackPreference {
  String get prefsValue => name;

  String get wireValue => name;

  static TunStackPreference fromPrefs(String? raw) {
    for (final e in TunStackPreference.values) {
      if (e.name == raw) return e;
    }
    return TunStackPreference.gvisor;
  }
}

enum DnsStrategyPreference { ipv4Only, preferIpv4, preferIpv6, ipv6Only }

extension DnsStrategyPreferenceX on DnsStrategyPreference {
  String get prefsValue => name;

  String get wireValue => switch (this) {
    DnsStrategyPreference.ipv4Only => 'ipv4_only',
    DnsStrategyPreference.preferIpv4 => 'prefer_ipv4',
    DnsStrategyPreference.preferIpv6 => 'prefer_ipv6',
    DnsStrategyPreference.ipv6Only => 'ipv6_only',
  };

  static DnsStrategyPreference fromPrefs(String? raw) {
    for (final e in DnsStrategyPreference.values) {
      if (e.name == raw) return e;
    }
    return DnsStrategyPreference.ipv4Only;
  }
}

/// Remote DNS transport for sing-box (`type`) / Xray address prefixes.
enum DnsRemoteProtocol { udp, tls, https }

extension DnsRemoteProtocolX on DnsRemoteProtocol {
  String get prefsValue => name;

  /// sing-box DNS server `type`.
  String get singboxType => name;

  static DnsRemoteProtocol fromPrefs(String? raw) {
    for (final e in DnsRemoteProtocol.values) {
      if (e.name == raw) return e;
    }
    // Through the tunnel UDP DNS is already encrypted. DoT adds a TLS hop.
    return DnsRemoteProtocol.udp;
  }
}

enum VpnLogLevel { warn, info, debug, trace }

extension VpnLogLevelX on VpnLogLevel {
  String get prefsValue => name;

  String get singboxLevel => name;

  String get xrayLevel => switch (this) {
    VpnLogLevel.warn => 'warning',
    VpnLogLevel.info => 'info',
    VpnLogLevel.debug => 'debug',
    VpnLogLevel.trace => 'debug',
  };

  static VpnLogLevel fromPrefs(String? raw) {
    for (final e in VpnLogLevel.values) {
      if (e.name == raw) return e;
    }
    return VpnLogLevel.warn;
  }
}

class TunTechOptions {
  const TunTechOptions({
    this.mtu = 1420,
    this.stack = TunStackPreference.gvisor,
    this.strictRoute = false,
    this.enableIpv6 = false,
    this.useFragment = false,
    this.useMux = false,
    this.allowLan = true,
    this.dnsRemote = '8.8.8.8',
    this.dnsLocal = '1.1.1.1',
    this.dnsRemoteProtocol = DnsRemoteProtocol.udp,
    this.dnsStrategy = DnsStrategyPreference.ipv4Only,
    this.sniffTimeoutMs = 100,
    this.logLevel = VpnLogLevel.warn,
    this.trafficTrace = false,
  });

  final int mtu;
  final TunStackPreference stack;

  /// Maps to sing-box `strict_route` / Happ «блок привязки к туннелю».
  final bool strictRoute;
  final bool enableIpv6;

  /// Xray outbound fragmentation (experimental).
  final bool useFragment;

  /// Xray outbound mux (experimental).
  final bool useMux;

  /// Private LAN stays direct (not through the proxy). Default on.
  final bool allowLan;
  final String dnsRemote;
  final String dnsLocal;

  /// UDP / DoT (tls) / DoH (https) for remote DNS. Default UDP (in-tunnel).
  final DnsRemoteProtocol dnsRemoteProtocol;
  final DnsStrategyPreference dnsStrategy;
  final int sniffTimeoutMs;
  final VpnLogLevel logLevel;

  /// Dump inbound/outbound, hev, and olcRTC ICE/handshake into the diag ring.
  final bool trafficTrace;

  /// Last options from [AppState.connect] — Windows sidecar TUN wrap reads it.
  static TunTechOptions current = const TunTechOptions();

  /// debug/trace radio or the traffic-trace switch.
  bool get verboseLogs =>
      trafficTrace ||
      logLevel == VpnLogLevel.debug ||
      logLevel == VpnLogLevel.trace;

  String get effectiveSingboxLevel {
    if (trafficTrace || logLevel == VpnLogLevel.trace) return 'trace';
    return logLevel.singboxLevel;
  }

  String get effectiveXrayLevel {
    if (verboseLogs) return 'debug';
    // Xray "info" logs every SOCKS/gRPC hop — kills phones. Keep quiet unless debug.
    return switch (logLevel) {
      VpnLogLevel.warn || VpnLogLevel.info => 'warning',
      VpnLogLevel.debug || VpnLogLevel.trace => 'debug',
    };
  }

  static const mtuChoices = [1280, 1400, 1420, 1450, 1500];

  TunTechOptions copyWith({
    int? mtu,
    TunStackPreference? stack,
    bool? strictRoute,
    bool? enableIpv6,
    bool? useFragment,
    bool? useMux,
    bool? allowLan,
    String? dnsRemote,
    String? dnsLocal,
    DnsRemoteProtocol? dnsRemoteProtocol,
    DnsStrategyPreference? dnsStrategy,
    int? sniffTimeoutMs,
    VpnLogLevel? logLevel,
    bool? trafficTrace,
  }) {
    return TunTechOptions(
      mtu: mtu ?? this.mtu,
      stack: stack ?? this.stack,
      strictRoute: strictRoute ?? this.strictRoute,
      enableIpv6: enableIpv6 ?? this.enableIpv6,
      useFragment: useFragment ?? this.useFragment,
      useMux: useMux ?? this.useMux,
      allowLan: allowLan ?? this.allowLan,
      dnsRemote: dnsRemote ?? this.dnsRemote,
      dnsLocal: dnsLocal ?? this.dnsLocal,
      dnsRemoteProtocol: dnsRemoteProtocol ?? this.dnsRemoteProtocol,
      dnsStrategy: dnsStrategy ?? this.dnsStrategy,
      sniffTimeoutMs: sniffTimeoutMs ?? this.sniffTimeoutMs,
      logLevel: logLevel ?? this.logLevel,
      trafficTrace: trafficTrace ?? this.trafficTrace,
    );
  }

  Map<String, dynamic> toMeta() => {
    'mtu': mtu,
    'stack': stack.wireValue,
    'strict_route': strictRoute,
    'enable_ipv6': enableIpv6,
    'use_fragment': useFragment,
    'use_mux': useMux,
    'allow_lan': allowLan,
    'dns_remote': dnsRemote,
    'dns_local': dnsLocal,
    'dns_remote_protocol': dnsRemoteProtocol.prefsValue,
    'dns_strategy': dnsStrategy.wireValue,
    'sniff_timeout_ms': sniffTimeoutMs,
    'log_level': logLevel.prefsValue,
    'traffic_trace': trafficTrace,
  };
}
