import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/smart_connect/path_metrics.dart';
import 'package:vpn_mastery/services/smart_connect/preferences.dart';

class SmartPriority {
  const SmartPriority({
    required this.modern,
    required this.latency,
    required this.allowedCountry,
    required this.favoriteCountry,
    required this.preferredProtocol,
    required this.reliability,
  });

  final int modern;
  final int latency;
  final int allowedCountry;
  final int favoriteCountry;
  final int preferredProtocol;
  final int reliability;

  int get total =>
      modern +
      latency +
      allowedCountry +
      favoriteCountry +
      preferredProtocol +
      reliability;

  String explain({required bool russian}) {
    final parts = <String>[
      if (modern > 0)
        '${russian ? "современный протокол" : "modern protocol"} +$modern',
      if (latency > 0) '${russian ? "задержка" : "latency"} +$latency',
      if (allowedCountry > 0)
        '${russian ? "разрешённая страна" : "allowed country"} +$allowedCountry',
      if (favoriteCountry > 0)
        '${russian ? "любимая страна" : "favorite country"} +$favoriteCountry',
      if (preferredProtocol > 0)
        '${russian ? "любимый протокол" : "preferred protocol"} +$preferredProtocol',
      if (reliability != 0)
        '${russian ? "история работы" : "reliability"} ${reliability > 0 ? "+" : ""}$reliability',
    ];
    return '${russian ? "Приоритет" : "Priority"} $total: ${parts.join(', ')}';
  }
}

SmartPriority smartPriorityFor({
  required Profile profile,
  required PathSample sample,
  required SmartCountryMode countryMode,
  required Set<String> selectedCountries,
  String? favoriteCountry,
  ProxyProtocol? preferredProtocol,
  int successes = 0,
  int failures = 0,
}) {
  final ping = sample.throughMs ?? sample.meanMs;
  final latency = ping == null || ping <= 0
      ? 0
      : ping <= 100
      ? 5
      : ping <= 200
      ? 3
      : ping <= 350
      ? 1
      : 0;
  final code = profile.countryCode;
  return SmartPriority(
    modern: isModernSmartProtocol(profile.protocol) ? 2 : 0,
    latency: latency,
    allowedCountry:
        countryMode != SmartCountryMode.exclude &&
            code != null &&
            selectedCountries.contains(code)
        ? 1
        : 0,
    favoriteCountry: code != null && code == favoriteCountry ? 3 : 0,
    preferredProtocol: profile.protocol == preferredProtocol ? 4 : 0,
    reliability: (successes * 2 - failures * 4).clamp(-12, 6),
  );
}
