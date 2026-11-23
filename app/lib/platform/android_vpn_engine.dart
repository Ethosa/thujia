import 'dart:async';
import 'package:flutter/services.dart';
import 'package:vpn_mastery/platform/vpn_engine.dart';
import 'package:vpn_mastery/platform/vpn_types.dart';
import 'package:vpn_mastery/services/core_info.dart';
import 'package:vpn_mastery/utils/diag_log_tail.dart';
import 'package:vpn_mastery/services/ping_service.dart';
import 'package:vpn_mastery/services/local_proxy_auth.dart';
import 'package:vpn_mastery/services/through_http_probe.dart';
import 'package:vpn_mastery/services/through_probe_result.dart';

class AndroidVpnEngine implements VpnEngine {
  AndroidVpnEngine({
    MethodChannel? methods,
    EventChannel? events,
  })  : _methods = methods ??
            const MethodChannel('com.vpnmastery.vpn_mastery/vpn'),
        _events = events ??
            const EventChannel('com.vpnmastery.vpn_mastery/vpn_status');

  final MethodChannel _methods;

  /// Mirrors [setDiagLogSettings]; defaults match the app defaults so
  /// early boot logging is not dropped.
  bool _diagEnabled = true;
  bool _diagVerbose = false;
  final EventChannel _events;
  Stream<String>? _statusStream;

  @override
  Stream<String> get statusStream =>
      _statusStream ??= _events
          .receiveBroadcastStream()
          .map((e) => e?.toString() ?? 'disconnected');

  @override
  Future<bool> prepare() async {
    final result = await _methods.invokeMethod<bool>('prepare');
    return result ?? false;
  }

  @override
  Future<bool> requestNotificationPermission() async {
    final result =
        await _methods.invokeMethod<bool>('requestNotificationPermission');
    return result ?? false;
  }

  @override
  Future<bool> areNotificationsEnabled() async {
    final result =
        await _methods.invokeMethod<bool>('areNotificationsEnabled');
    return result ?? false;
  }

  @override
  Future<void> openNotificationSettings() async {
    await _methods.invokeMethod<void>('openNotificationSettings');
  }

  @override
  Future<void> start({
    required String configJson,
    required String title,
    String coreId = 'singbox',
    String? text,
    String? stopLabel,
    String? subtext,
  }) async {
    await _methods.invokeMethod<void>('start', {
      'config': configJson,
      'title': title,
      'coreId': coreId,
      'text': ?text,
      'stopLabel': ?stopLabel,
      'subtext': ?subtext,
    });
  }

  @override
  Future<void> stop() async {
    await _methods.invokeMethod<void>('stop');
  }

  @override
  Future<void> updateNotification({
    required String title,
    String? text,
    String? subtext,
    int? pingMs,
    String? coreId,
    int? connectedAtMs,
  }) async {
    await _methods.invokeMethod<void>('updateNotification', {
      'title': title,
      'text': ?text,
      'subtext': ?subtext,
      'pingMs': ?pingMs,
      'coreId': ?coreId,
      'connectedAtMs': ?connectedAtMs,
    });
  }

  @override
  Future<void> showVpnAlert({
    required String title,
    required String text,
  }) async {
    await _methods.invokeMethod<void>('showVpnAlert', {
      'title': title,
      'text': text,
    });
  }

  @override
  Future<void> cancelVpnAlert() async {
    await _methods.invokeMethod<void>('cancelVpnAlert');
  }

  @override
  Future<String> status() async {
    final result = await _methods.invokeMethod<String>('status');
    return result ?? 'disconnected';
  }

  @override
  Future<String> version() async {
    final result = await _methods.invokeMethod<String>('version');
    return result ?? 'unknown';
  }

  @override
  Future<AboutInfo> aboutInfo() async {
    final raw = await _methods.invokeMethod<Map<dynamic, dynamic>>('aboutInfo');
    if (raw == null) return AboutInfo.unknown();
    return AboutInfo.fromMap(Map<dynamic, dynamic>.from(raw));
  }

  @override
  Future<List<InstalledAppInfo>> listInstalledApps() async {
    final raw = await _methods.invokeMethod<List<dynamic>>('listInstalledApps');
    if (raw == null) return const [];
    return raw
        .whereType<Map>()
        .map((e) => InstalledAppInfo.fromMap(Map<dynamic, dynamic>.from(e)))
        .where((e) => e.packageName.isNotEmpty)
        .toList();
  }

  @override
  Future<Uint8List?> getAppIcon(String packageName) async {
    if (packageName.isEmpty) return null;
    final raw = await _methods.invokeMethod<dynamic>(
      'getAppIcon',
      {'packageName': packageName},
    );
    if (raw is Uint8List) return raw;
    if (raw is List<int>) return Uint8List.fromList(raw);
    return null;
  }

  @override
  Future<String> getDiagLogs() async {
    final result = await _methods.invokeMethod<String>('getDiagLogs');
    return result ?? '';
  }

  @override
  Future<String> getDiagLogTail([int maxLines = 300]) async {
    return tailLogText(await getDiagLogs(), maxLines: maxLines);
  }

  @override
  Future<void> clearDiagLogs() async {
    await _methods.invokeMethod<void>('clearDiagLogs');
  }

  @override
  Future<String> exportDiagLogs() async {
    final path = await _methods.invokeMethod<String>('exportDiagLogs');
    return path ?? '';
  }

  @override
  Future<String> shareDiagLogs() async {
    final path = await _methods.invokeMethod<String>('shareDiagLogs');
    return path ?? '';
  }

  @override
  Future<void> probeStop() async {
    try {
      await _methods.invokeMethod<void>('probeStop');
    } catch (_) {}
  }

  @override
  Future<void> openUri(String uri) async {
    await _methods.invokeMethod<void>('openUri', {'uri': uri});
  }

  @override
  Future<ThroughProbeResult> urlTestThrough({
    required String coreId,
    required String configJson,
    required String url,
    int listenPort = 18765,
    bool measureSpeed = false,
    bool measureLatency = true,
    bool useLiveInbound = false,
  }) async {
    if (useLiveInbound && listenPort <= 0) {
      return probeThroughDirectHttp(
        url: url,
        measureLatency: measureLatency,
        measureSpeed: measureSpeed,
      );
    }
    if (coreId == 'awg' || coreId == 'amneziaWg') {
      return const ThroughProbeResult();
    }
    if (useLiveInbound) {
      return probeThroughLocalHttp(
        url: url,
        listenPort: listenPort,
        measureLatency: measureLatency,
        measureSpeed: measureSpeed,
      );
    }
    try {
      final raw = await _methods
          .invokeMethod<dynamic>('urlTestThrough', {
            'coreId': coreId,
            'config': configJson,
            'url': url,
            'listenPort': listenPort,
            'measureSpeed': measureSpeed,
            'measureLatency': measureLatency,
          })
          .timeout(kThroughProbeTimeout);
      if (raw is Map) {
        final ms = (raw['ms'] as num?)?.toInt();
        final mbps = (raw['mbps'] as num?)?.toDouble();
        if (measureLatency && (ms == null || ms < 0)) {
          return const ThroughProbeResult();
        }
        return ThroughProbeResult(
          latencyMs: (ms != null && ms >= 0) ? ms : null,
          mbps: mbps,
        );
      }
      if (raw is int && raw >= 0) {
        return ThroughProbeResult(latencyMs: raw);
      }
      return const ThroughProbeResult();
    } catch (_) {
      return const ThroughProbeResult();
    }
  }

  @override
  Future<List<ThroughProbeResult>> urlTestThroughBatch({
    required String coreId,
    required String configJson,
    required String url,
    required List<int> listenPorts,
    bool measureSpeed = false,
    bool measureLatency = true,
  }) async {
    if (listenPorts.isEmpty || configJson.isEmpty || url.isEmpty) {
      return const [];
    }
    try {
      final raw = await _methods
          .invokeMethod<dynamic>('urlTestThroughBatch', {
            'coreId': coreId,
            'config': configJson,
            'url': url,
            'listenPorts': listenPorts,
            'measureSpeed': measureSpeed,
            'measureLatency': measureLatency,
          })
          .timeout(kThroughBatchProbeTimeout);
      List<dynamic>? msRaw;
      List<dynamic>? mbpsRaw;
      if (raw is Map) {
        msRaw = raw['ms'] as List?;
        mbpsRaw = raw['mbps'] as List?;
      }
      return [
        for (var i = 0; i < listenPorts.length; i++)
          ThroughProbeResult(
            latencyMs: sanitizeThroughPingMs(
              i < (msRaw?.length ?? 0) ? (msRaw![i] as num?)?.toInt() : null,
            ),
            mbps: () {
              if (i >= (mbpsRaw?.length ?? 0)) return null;
              final v = (mbpsRaw![i] as num?)?.toDouble();
              if (v == null || v <= 0) return null;
              return v;
            }(),
          ),
      ];
    } catch (_) {
      return [for (final _ in listenPorts) const ThroughProbeResult()];
    }
  }

  @override
  Future<ThroughProbeResult> urlTestThroughSocks({
    required String coreId,
    required String configText,
    required String url,
    required int socksPort,
    bool measureLatency = true,
    bool measureSpeed = false,
    bool useLiveSocks = false,
  }) async {
    if (!measureLatency && !measureSpeed) return const ThroughProbeResult();
    try {
      final probeUrl = url.trim().isEmpty ? kThroughLatencyUrl : url;
      final raw = await _methods
          .invokeMethod<dynamic>('urlTestThroughSocks', {
            'coreId': coreId,
            'config': configText,
            'url': probeUrl,
            'socksPort': socksPort,
            'useLiveSocks': useLiveSocks,
            if (useLiveSocks && LocalProxyAuth.current != null) ...{
              'proxyUser': LocalProxyAuth.current!.username,
              'proxyPass': LocalProxyAuth.current!.password,
            },
            'measureSpeed': measureSpeed,
            'measureLatency': measureLatency,
          })
      .timeout(const Duration(seconds: 16));
      if (raw is Map) {
        final ms = sanitizeThroughPingMs((raw['ms'] as num?)?.toInt());
        final mbps = (raw['mbps'] as num?)?.toDouble();
        if (!measureLatency || ms != null) {
          return ThroughProbeResult(latencyMs: ms, mbps: mbps);
        }
      }
      return const ThroughProbeResult();
    } catch (_) {
      return const ThroughProbeResult();
    }
  }

  @override
  Future<void> appendDiagLog({
    required String message,
    String tag = 'flutter',
    String level = 'I',
  }) async {
    // Mirrors the native gate: a disabled journal must not cost a platform
    // channel round-trip per line either.
    if (!_diagEnabled) return;
    if (level == 'D' && !_diagVerbose) return;
    await _methods.invokeMethod<void>('appendDiagLog', {
      'message': message,
      'tag': tag,
      'level': level,
    });
  }

  @override
  Future<List<CoreInfo>> coresInfo() async {
    try {
      final raw = await _methods.invokeMethod<List<dynamic>>('coresInfo');
      return CoreInfo.fromList(raw);
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<void> setDiagLogSettings({
    required bool enabled,
    required bool verbose,
  }) async {
    _diagEnabled = enabled;
    _diagVerbose = verbose;
    try {
      await _methods.invokeMethod<void>('setDiagLogSettings', {
        'enabled': enabled,
        'verbose': verbose,
      });
    } catch (_) {}
  }

  @override
  Future<TrafficSnapshot> trafficSnapshot() async {
    try {
      final raw = await _methods.invokeMethod<Map<dynamic, dynamic>>(
        'trafficSnapshot',
      );
      if (raw == null) return const TrafficSnapshot();
      return TrafficSnapshot(
        rxBytes: (raw['rxBytes'] as num?)?.toInt() ?? 0,
        txBytes: (raw['txBytes'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return const TrafficSnapshot();
    }
  }
}
