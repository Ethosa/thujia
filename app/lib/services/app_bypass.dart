enum AppBypassMode {
  /// All apps go through VPN (except this app itself).
  off,

  /// Selected apps bypass VPN; everything else uses VPN.
  exclude,

  /// Only selected apps use VPN; everything else bypasses.
  include,
}

extension AppBypassModeX on AppBypassMode {
  String get prefsValue => name;

  static AppBypassMode fromPrefs(String? raw) {
    return AppBypassMode.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => AppBypassMode.off,
    );
  }
}
