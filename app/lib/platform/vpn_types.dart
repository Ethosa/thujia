class TrafficSnapshot {
  const TrafficSnapshot({this.rxBytes = 0, this.txBytes = 0});

  final int rxBytes;
  final int txBytes;
}

class InstalledAppInfo {
  const InstalledAppInfo({required this.packageName, required this.label});

  final String packageName;
  final String label;

  factory InstalledAppInfo.fromMap(Map<dynamic, dynamic> map) {
    return InstalledAppInfo(
      packageName: '${map['packageName'] ?? ''}',
      label: '${map['label'] ?? map['packageName'] ?? ''}',
    );
  }
}

class AboutInfo {
  const AboutInfo({
    required this.appName,
    required this.packageName,
    required this.versionName,
    required this.versionCode,
    required this.libboxVersion,
    required this.singboxVersion,
    required this.xrayVersion,
    required this.mihomoVersion,
    required this.awgVersion,
    required this.trusttunnelVersion,
    required this.olcrtcVersion,
    required this.androidSdk,
    required this.androidRelease,
    required this.device,
    required this.abi,
    required this.abis,
    required this.cores,
    required this.protocols,
    required this.processes,
  });

  final String appName;
  final String packageName;
  final String versionName;
  final String versionCode;
  final String libboxVersion;
  final String singboxVersion;
  final String xrayVersion;
  final String mihomoVersion;
  final String awgVersion;
  final String trusttunnelVersion;
  final String olcrtcVersion;
  final String androidSdk;
  final String androidRelease;
  final String device;
  final String abi;
  final String abis;
  final String cores;
  final String protocols;
  final String processes;

  factory AboutInfo.unknown() => const AboutInfo(
    appName: 'Thujia',
    packageName: '—',
    versionName: '—',
    versionCode: '—',
    libboxVersion: '—',
    singboxVersion: '—',
    xrayVersion: '—',
    mihomoVersion: '—',
    awgVersion: '—',
    trusttunnelVersion: '—',
    olcrtcVersion: '—',
    androidSdk: '—',
    androidRelease: '—',
    device: '—',
    abi: '—',
    abis: '—',
    cores:
        'sing-box · Xray · Mihomo · AmneziaWG · TrustTunnel · olcRTC · Mieru · qWDTT · CSQTT · OpenFlux',
    protocols:
        'VLESS · VMess · Trojan · SS · SOCKS5 · HTTP CONNECT · HY2 · WG · Naive · AnyTLS · TUIC · AWG · TrustTunnel · olcRTC · Mieru · qWDTT · CSQTT · OpenFlux · MTProto',
    processes:
        'main · :xray · :awg · :tt · :olcrtc · :mieru · :qwdtt · :csqtt · :openflux · :mihomo · :probe',
  );

  factory AboutInfo.fromMap(Map<dynamic, dynamic> map) {
    final libbox = '${map['libboxVersion'] ?? '—'}';
    return AboutInfo(
      appName: '${map['appName'] ?? 'Thujia'}',
      packageName: '${map['packageName'] ?? '—'}',
      versionName: '${map['versionName'] ?? '—'}',
      versionCode: '${map['versionCode'] ?? '—'}',
      libboxVersion: libbox,
      singboxVersion: '${map['singboxVersion'] ?? libbox}',
      xrayVersion: '${map['xrayVersion'] ?? '—'}',
      mihomoVersion: '${map['mihomoVersion'] ?? '—'}',
      awgVersion: '${map['awgVersion'] ?? '—'}',
      trusttunnelVersion: '${map['trusttunnelVersion'] ?? '—'}',
      olcrtcVersion: '${map['olcrtcVersion'] ?? '—'}',
      androidSdk: '${map['androidSdk'] ?? '—'}',
      androidRelease: '${map['androidRelease'] ?? '—'}',
      device: '${map['device'] ?? '—'}',
      abi: '${map['abi'] ?? '—'}',
      abis: '${map['abis'] ?? map['abi'] ?? '—'}',
      cores: '${map['cores'] ?? 'sing-box · Xray · AmneziaWG'}',
      protocols: '${map['protocols'] ?? '—'}',
      processes: '${map['processes'] ?? '—'}',
    );
  }
}
