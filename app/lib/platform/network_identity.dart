import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/services/connect_policy.dart';

class WifiSnapshot {
  const WifiSnapshot({required this.onWifi, this.ssid});

  final bool onWifi;
  final String? ssid;

  String get normalizedSsid => ssid == null ? '' : normalizeWifiSsid(ssid!);
}

/// Current Wi-Fi SSID when the OS exposes it (no location prompt).
class NetworkIdentity {
  NetworkIdentity._();

  static const _android = MethodChannel('com.vpnmastery.vpn_mastery/vpn');
  static const _windows = MethodChannel('com.vpnmastery.vpn_mastery/windows');

  /// Whether Android has a validated physical link. Null means the platform
  /// method is unavailable, so callers may use their existing fallback.
  static Future<bool?> hasUnderlyingNetwork() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    try {
      return await _android.invokeMethod<bool>('hasUnderlyingNetwork');
    } catch (_) {
      return null;
    }
  }

  static Future<WifiSnapshot> snapshot() async {
    if (kIsWeb) return const WifiSnapshot(onWifi: false);
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        final raw = await _android.invokeMethod<dynamic>('wifiSnapshot');
        return _fromMap(raw);
      }
      if (isWindowsHost) {
        final raw = await _windows.invokeMethod<dynamic>('wifiSnapshot');
        return _fromMap(raw);
      }
    } catch (_) {}
    return const WifiSnapshot(onWifi: false);
  }

  static WifiSnapshot _fromMap(dynamic raw) {
    if (raw is! Map) return const WifiSnapshot(onWifi: false);
    final onWifi = raw['onWifi'] == true;
    final ssid = raw['ssid']?.toString();
    final cleaned = ssid == null ? '' : normalizeWifiSsid(ssid);
    return WifiSnapshot(onWifi: onWifi, ssid: cleaned.isEmpty ? null : cleaned);
  }
}
