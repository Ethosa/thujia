/// When Smart Connect may start a tunnel after the app launches.
enum LaunchConnectPolicy {
  never,
  always,
  awayFromHome,
}

extension LaunchConnectPolicyX on LaunchConnectPolicy {
  String get prefsValue => name;

  static LaunchConnectPolicy fromPrefs(
    String? raw, {
    required bool legacyOnLaunch,
  }) {
    switch (raw) {
      case 'always':
        return LaunchConnectPolicy.always;
      case 'awayFromHome':
        return LaunchConnectPolicy.awayFromHome;
      case 'never':
        return LaunchConnectPolicy.never;
      default:
        return legacyOnLaunch
            ? LaunchConnectPolicy.always
            : LaunchConnectPolicy.never;
    }
  }
}

String normalizeWifiSsid(String raw) {
  var s = raw.trim();
  if (s.length >= 2 && s.startsWith('"') && s.endsWith('"')) {
    s = s.substring(1, s.length - 1).trim();
  }
  if (s == '<unknown ssid>' || s == 'unknown ssid') return '';
  return s.toLowerCase();
}

/// Pure launch-connect gate so tests do not need Wi-Fi APIs.
bool shouldAutoConnectOnLaunch({
  required LaunchConnectPolicy policy,
  required bool smartConnect,
  required bool vpnDisconnected,
  required bool onWifi,
  required String? wifiSsid,
  required List<String> homeSsids,
}) {
  if (!smartConnect || !vpnDisconnected) return false;
  switch (policy) {
    case LaunchConnectPolicy.never:
      return false;
    case LaunchConnectPolicy.always:
      return true;
    case LaunchConnectPolicy.awayFromHome:
      final homes = {
        for (final h in homeSsids)
          normalizeWifiSsid(h),
      }..removeWhere((e) => e.isEmpty);
      if (!onWifi) return true;
      final ssid = wifiSsid == null ? '' : normalizeWifiSsid(wifiSsid);
      if (homes.isEmpty) return true;
      if (ssid.isEmpty) return false;
      return !homes.contains(ssid);
  }
}
