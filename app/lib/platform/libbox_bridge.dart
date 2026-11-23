import 'dart:typed_data';

import 'package:vpn_mastery/platform/vpn_engine.dart';
import 'package:vpn_mastery/platform/vpn_engine_factory.dart';
import 'package:vpn_mastery/platform/vpn_types.dart';
import 'package:vpn_mastery/services/core_info.dart';
import 'package:vpn_mastery/services/through_probe_result.dart';

export 'package:vpn_mastery/platform/vpn_types.dart';
export 'package:vpn_mastery/services/through_probe_result.dart';

/// Facade used by [AppState]. Android MethodChannel vs Windows sing-box TUN.
class LibboxBridge {
  LibboxBridge({VpnEngine? engine}) : _engine = engine ?? createVpnEngine();

  final VpnEngine _engine;

  Stream<String> get statusStream => _engine.statusStream;

  Future<bool> prepare() => _engine.prepare();

  Future<bool> requestNotificationPermission() =>
      _engine.requestNotificationPermission();

  Future<bool> areNotificationsEnabled() => _engine.areNotificationsEnabled();

  Future<void> openNotificationSettings() =>
      _engine.openNotificationSettings();

  Future<void> start({
    required String configJson,
    required String title,
    String coreId = 'singbox',
    String? text,
    String? stopLabel,
    String? subtext,
  }) {
    return _engine.start(
      configJson: configJson,
      title: title,
      coreId: coreId,
      text: text,
      stopLabel: stopLabel,
      subtext: subtext,
    );
  }

  Future<void> stop() => _engine.stop();

  Future<void> updateNotification({
    required String title,
    String? text,
    String? subtext,
    int? pingMs,
    String? coreId,
    int? connectedAtMs,
  }) {
    return _engine.updateNotification(
      title: title,
      text: text,
      subtext: subtext,
      pingMs: pingMs,
      coreId: coreId,
      connectedAtMs: connectedAtMs,
    );
  }

  Future<void> showVpnAlert({required String title, required String text}) =>
      _engine.showVpnAlert(title: title, text: text);

  Future<void> cancelVpnAlert() => _engine.cancelVpnAlert();

  Future<String> status() => _engine.status();

  Future<String> version() => _engine.version();

  Future<AboutInfo> aboutInfo() => _engine.aboutInfo();

  Future<List<InstalledAppInfo>> listInstalledApps() =>
      _engine.listInstalledApps();

  Future<Uint8List?> getAppIcon(String packageName) =>
      _engine.getAppIcon(packageName);

  Future<String> getDiagLogs() => _engine.getDiagLogs();

  Future<String> getDiagLogTail([int maxLines = 300]) =>
      _engine.getDiagLogTail(maxLines);

  Future<void> clearDiagLogs() => _engine.clearDiagLogs();

  Future<String> exportDiagLogs() => _engine.exportDiagLogs();

  Future<String> shareDiagLogs() => _engine.shareDiagLogs();

  Future<void> probeStop() => _engine.probeStop();

  Future<void> openUri(String uri) => _engine.openUri(uri);

  Future<ThroughProbeResult> urlTestThrough({
    required String coreId,
    required String configJson,
    required String url,
    int listenPort = 18765,
    bool measureSpeed = false,
    bool measureLatency = true,
    bool useLiveInbound = false,
  }) {
    return _engine.urlTestThrough(
      coreId: coreId,
      configJson: configJson,
      url: url,
      listenPort: listenPort,
      measureSpeed: measureSpeed,
      measureLatency: measureLatency,
      useLiveInbound: useLiveInbound,
    );
  }

  Future<List<ThroughProbeResult>> urlTestThroughBatch({
    required String coreId,
    required String configJson,
    required String url,
    required List<int> listenPorts,
    bool measureSpeed = false,
    bool measureLatency = true,
  }) {
    return _engine.urlTestThroughBatch(
      coreId: coreId,
      configJson: configJson,
      url: url,
      listenPorts: listenPorts,
      measureSpeed: measureSpeed,
      measureLatency: measureLatency,
    );
  }

  Future<ThroughProbeResult> urlTestThroughSocks({
    required String coreId,
    required String configText,
    required String url,
    required int socksPort,
    bool measureLatency = true,
    bool measureSpeed = false,
    bool useLiveSocks = false,
  }) {
    return _engine.urlTestThroughSocks(
      coreId: coreId,
      configText: configText,
      url: url,
      socksPort: socksPort,
      measureLatency: measureLatency,
      measureSpeed: measureSpeed,
      useLiveSocks: useLiveSocks,
    );
  }

  Future<void> appendDiagLog({
    required String message,
    String tag = 'flutter',
    String level = 'I',
  }) {
    return _engine.appendDiagLog(message: message, tag: tag, level: level);
  }

  Future<TrafficSnapshot> trafficSnapshot() => _engine.trafficSnapshot();

  Future<List<CoreInfo>> coresInfo() => _engine.coresInfo();

  Future<void> setDiagLogSettings({
    required bool enabled,
    required bool verbose,
  }) {
    return _engine.setDiagLogSettings(enabled: enabled, verbose: verbose);
  }
}
