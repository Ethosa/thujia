import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class AndroidIntents {
  AndroidIntents._();

  static const _methods = MethodChannel('com.vpnmastery.vpn_mastery/vpn');
  static const _pending = EventChannel(
    'com.vpnmastery.vpn_mastery/pending_action',
  );

  static bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<Map<String, int>> takeAppConnectionCounts() async {
    if (!_android) return {};
    try {
      final raw = await _methods.invokeMethod<Map<dynamic, dynamic>>(
        'takeAppConnectionCounts',
      );
      return {
        for (final e in (raw ?? {}).entries)
          '${e.key}': (e.value as num).toInt(),
      };
    } catch (_) {
      return {};
    }
  }

  static Future<void> setAppAnalysisEnabled(bool enabled) async {
    if (!_android) return;
    try {
      await _methods.invokeMethod<void>('setAppAnalysisEnabled', {
        'enabled': enabled,
      });
    } catch (_) {}
  }

  static Future<Map<String, String?>?> takePendingAction() async {
    if (!_android) return null;
    try {
      final raw = await _methods.invokeMethod<dynamic>('takePendingAction');
      if (raw is Map) {
        return {
          'action': raw['action']?.toString(),
          'text': raw['text']?.toString(),
        };
      }
    } catch (_) {}
    return null;
  }

  static Stream<Map<String, String?>> pendingStream() {
    if (!_android) return const Stream.empty();
    return _pending
        .receiveBroadcastStream()
        .map((event) {
          if (event is Map) {
            return {
              'action': event['action']?.toString(),
              'text': event['text']?.toString(),
            };
          }
          return <String, String?>{};
        })
        .handleError((_, _) {});
  }

  static Future<bool> isIgnoringBatteryOptimizations() async {
    if (!_android) return true;
    try {
      final v = await _methods.invokeMethod<bool>(
        'isIgnoringBatteryOptimizations',
      );
      return v ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openBatteryOptimizationSettings() async {
    if (!_android) return;
    try {
      await _methods.invokeMethod<void>('openBatteryOptimizationSettings');
    } catch (_) {}
  }

  static Future<void> openVpnSettings() async {
    if (!_android) return;
    try {
      await _methods.invokeMethod<void>('openVpnSettings');
    } catch (_) {}
  }
}
