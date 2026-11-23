import 'dart:typed_data';

import 'package:vpn_mastery/platform/vpn_types.dart';
import 'package:vpn_mastery/services/core_info.dart';
import 'package:vpn_mastery/services/through_probe_result.dart';

/// Platform tunnel owner. Android = VpnService; Windows = sing-box + Wintun.
abstract class VpnEngine {
  Stream<String> get statusStream;

  Future<bool> prepare();

  Future<bool> requestNotificationPermission();

  Future<bool> areNotificationsEnabled();

  Future<void> openNotificationSettings();

  Future<void> start({
    required String configJson,
    required String title,
    String coreId = 'singbox',
    String? text,
    String? stopLabel,
    String? subtext,
  });

  Future<void> stop();

  Future<void> updateNotification({
    required String title,
    String? text,
    String? subtext,
    int? pingMs,
    String? coreId,
    int? connectedAtMs,
  });

  Future<void> showVpnAlert({required String title, required String text});

  Future<void> cancelVpnAlert();

  Future<String> status();

  Future<String> version();

  Future<AboutInfo> aboutInfo();

  Future<List<InstalledAppInfo>> listInstalledApps();

  Future<Uint8List?> getAppIcon(String packageName);

  Future<String> getDiagLogs();

  /// Last [maxLines] of the in-memory log. Cheaper than [getDiagLogs] on desktop.
  Future<String> getDiagLogTail([int maxLines = 300]);

  Future<void> clearDiagLogs();

  Future<String> exportDiagLogs();

  Future<String> shareDiagLogs();

  Future<void> probeStop();

  Future<void> openUri(String uri);

  Future<ThroughProbeResult> urlTestThrough({
    required String coreId,
    required String configJson,
    required String url,
    int listenPort = 18765,
    bool measureSpeed = false,
    bool measureLatency = true,
    bool useLiveInbound = false,
  });

  /// One core, many HTTP inbounds. Android libv2ray cannot run 16 cores.
  Future<List<ThroughProbeResult>> urlTestThroughBatch({
    required String coreId,
    required String configJson,
    required String url,
    required List<int> listenPorts,
    bool measureSpeed = false,
    bool measureLatency = true,
  });

  /// Sidecar SOCKS5 probe (mieru / trusttunnel / …) — no TUN.
  Future<ThroughProbeResult> urlTestThroughSocks({
    required String coreId,
    required String configText,
    required String url,
    required int socksPort,
    bool measureLatency = true,
    bool measureSpeed = false,
    bool useLiveSocks = false,
  });

  Future<void> appendDiagLog({
    required String message,
    String tag = 'flutter',
    String level = 'I',
  });

  Future<TrafficSnapshot> trafficSnapshot();

  /// Bundled engines + their real binary versions. Empty when the platform
  /// has no such inventory (desktop resolves versions from disk instead).
  Future<List<CoreInfo>> coresInfo() async => const [];

  /// Native writers respect this; engines without a shared journal ignore it.
  Future<void> setDiagLogSettings({
    required bool enabled,
    required bool verbose,
  }) async {}
}
