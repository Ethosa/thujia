import 'package:vpn_mastery/models/profile.dart';

enum SmartCountryMode { prefer, only, exclude }

bool smartCountryAllows(
  Profile profile,
  SmartCountryMode? mode,
  Set<String> countries,
) {
  if (mode == null) return false;
  final code = profile.countryCode;
  return switch (mode) {
    SmartCountryMode.prefer => true,
    SmartCountryMode.only => code != null && countries.contains(code),
    SmartCountryMode.exclude => code == null || !countries.contains(code),
  };
}

bool smartCandidateAllowed(
  Profile profile,
  SmartCountryMode? mode,
  Set<String> countries,
  Set<String> blockedProfileIds,
) =>
    !blockedProfileIds.contains(profile.id) &&
    smartCountryAllows(profile, mode, countries);

bool isModernSmartProtocol(ProxyProtocol protocol) => switch (protocol) {
  ProxyProtocol.openflux ||
  ProxyProtocol.hysteria2 ||
  ProxyProtocol.tuic ||
  ProxyProtocol.trusttunnel ||
  ProxyProtocol.naive ||
  ProxyProtocol.anytls ||
  ProxyProtocol.awg ||
  ProxyProtocol.wireguard ||
  ProxyProtocol.mieru ||
  ProxyProtocol.qwdtt ||
  ProxyProtocol.csqtt ||
  ProxyProtocol.olcrtc => true,
  _ => false,
};

bool shouldSwitchForActivity({
  required bool enabled,
  required int busySeconds,
  required int currentPingMs,
  required int alternativePingMs,
  required Duration sinceLastSwitch,
  required int currentFailures,
  required int alternativeFailures,
}) =>
    enabled &&
    busySeconds >= 30 &&
    sinceLastSwitch >= const Duration(minutes: 10) &&
    currentPingMs > 0 &&
    alternativePingMs > 0 &&
    alternativePingMs < currentPingMs * 0.65 &&
    alternativeFailures <= currentFailures;
