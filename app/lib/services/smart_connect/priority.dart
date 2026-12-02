import 'dart:math';

import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/smart_connect/path_metrics.dart';
import 'package:vpn_mastery/services/smart_connect/preferences.dart';

/// How quickly old success/failure counters lose weight.
const double kSmartHistoryHalfLifeDays = 14;

/// Fades the history counters to [now].
///
/// A node that failed once must not stay labelled "bad" forever. Every
/// two weeks the old sample weight halves, so a recovered node climbs back
/// and a node that started failing drops after a few attempts.
({int successes, int failures}) decaySmartHistory({
  required num successes,
  required num failures,
  DateTime? updatedAt,
  DateTime? now,
  double halfLifeDays = kSmartHistoryHalfLifeDays,
}) {
  var factor = 1.0;
  if (updatedAt != null && halfLifeDays > 0) {
    final ageMs = (now ?? DateTime.now()).difference(updatedAt).inMilliseconds;
    if (ageMs > 0) {
      factor = pow(
        0.5,
        ageMs / (halfLifeDays * Duration.millisecondsPerDay),
      ).toDouble();
    }
  }
  int count(num value) {
    final scaled = (value * factor).round();
    return scaled < 0 ? 0 : (scaled > 100 ? 100 : scaled);
  }

  return (successes: count(successes), failures: count(failures));
}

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

  static const maxTotal = 21;

  /// The four groups shown in the points sheet. Keeping the same grouping
  /// everywhere makes a node's score explainable at a glance.
  int get protocolPoints => modern + preferredProtocol;
  int get countryPoints => allowedCountry + favoriteCountry;

  int get total => latency + protocolPoints + countryPoints + reliability;

  String explain({required bool russian}) {
    String signed(int value) => value > 0 ? '+$value' : '$value';
    final parts = <String>[
      if (latency != 0) '${russian ? "пинг" : "ping"} ${signed(latency)}',
      if (protocolPoints != 0)
        '${russian ? "протокол" : "protocol"} ${signed(protocolPoints)}',
      if (countryPoints != 0)
        '${russian ? "страна" : "country"} ${signed(countryPoints)}',
      if (reliability != 0)
        '${russian ? "история" : "history"} ${signed(reliability)}',
    ];
    final head = '$total/$maxTotal';
    return parts.isEmpty ? head : '$head · ${parts.join(' · ')}';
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
  // Slow paths must rank below fast ones even when the slow node has more
  // bonuses. Otherwise a 2 s server with a favorite country could outrank a
  // 400 ms server in the "by points" list.
  final latency = ping == null || ping <= 0
      ? 0
      : ping <= 100
      ? 5
      : ping <= 200
      ? 3
      : ping <= 350
      ? 1
      : ping <= 600
      ? 0
      : ping <= 1000
      ? -2
      : ping <= 1500
      ? -4
      : -6;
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
