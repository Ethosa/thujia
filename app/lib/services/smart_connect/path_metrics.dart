import 'dart:math';

import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/smart_connect/network_condition.dart';
import 'package:vpn_mastery/services/smart_connect/transport_family.dart';

/// WireGuard / AmneziaWG handshake ping is not a working tunnel.
bool isKernelUdpTunnel(Profile profile) =>
    profile.protocol == ProxyProtocol.wireguard ||
    profile.protocol == ProxyProtocol.awg;

class PathSample {
  const PathSample({
    this.meanMs,
    this.jitterMs = 0,
    this.loss = 1,
    this.throughMs,
  });

  /// Mean RTT of successful TCP/ICMP samples.
  final int? meanMs;
  final double jitterMs;

  /// Failed-sample ratio in `0..1`.
  final double loss;
  final int? throughMs;

  bool get alive =>
      (meanMs != null && meanMs! > 0) || (throughMs != null && throughMs! > 0);
}

class ScoredCandidate {
  const ScoredCandidate({
    required this.profile,
    required this.family,
    required this.sample,
    required this.score,
  });

  final Profile profile;
  final TransportFamily family;
  final PathSample sample;
  final double score;
}

PathSample pathSampleFromRtts(List<int?> rtts) {
  if (rtts.isEmpty) return const PathSample();
  final ok = [
    for (final v in rtts)
      if (v != null && v > 0) v,
  ];
  final loss = (rtts.length - ok.length) / rtts.length;
  if (ok.isEmpty) {
    return PathSample(loss: loss);
  }
  final mean = ok.reduce((a, b) => a + b) / ok.length;
  var jitter = 0.0;
  if (ok.length >= 2) {
    final varSum = ok.fold<double>(0, (s, v) {
      final d = v - mean;
      return s + d * d;
    });
    jitter = sqrt(varSum / (ok.length - 1));
  }
  return PathSample(meanMs: mean.round(), jitterMs: jitter, loss: loss);
}

/// Lower is better.
double scoreCandidate({
  required PathSample sample,
  required TransportFamily family,
  required NetworkCondition net,
  bool hasReality = false,
  bool plainTcp = false,
  bool wireGuardLike = false,
}) {
  if (!sample.alive) return 1e9;
  final rtt = (sample.throughMs ?? sample.meanMs ?? 9999).toDouble();
  var bias = 0.0;
  if (net.udpBlocked && family == TransportFamily.udpFast) bias += 800;
  if (net.dpiLikely && family == TransportFamily.httpsCamo) bias -= 150;
  if (net.dpiLikely && hasReality) bias -= 80;
  if (net.dpiLikely && family == TransportFamily.udpFast) bias += 200;
  // TCP connect to :port looks "fast" but the tunneled path on PC is often
  // the worst of the subscription (user: VLESS TCP). Prefer gRPC/WS/HY2/TT.
  if (plainTcp) bias += 220;
  // WG/AWG "3ms ping" is UDP/TCP to the handshake port, not a working tunnel.
  if (wireGuardLike) bias += 900;
  return rtt + sample.jitterMs * 0.5 + sample.loss * 1000 + bias;
}

List<ScoredCandidate> rankCandidates({
  required Iterable<Profile> profiles,
  required Map<String, PathSample> samples,
  required NetworkCondition net,
}) {
  final out = <ScoredCandidate>[];
  for (final p in profiles) {
    final sample = samples[p.id] ?? const PathSample();
    final family = transportFamilyOf(p);
    out.add(
      ScoredCandidate(
        profile: p,
        family: family,
        sample: sample,
        score: scoreCandidate(
          sample: sample,
          family: family,
          net: net,
          hasReality: profileHasReality(p),
          plainTcp: p.isPlainTcpProxy,
          wireGuardLike: isKernelUdpTunnel(p),
        ),
      ),
    );
  }
  out.sort((a, b) => a.score.compareTo(b.score));
  return out;
}

/// Cap at [max] nodes: last winner, same country, then round-robin families.
List<Profile> shortlistProfiles({
  required List<Profile> eligible,
  String? lastWinnerId,
  String? countryCode,
  String? favoriteCountry,
  ProxyProtocol? preferredProtocol,
  int max = 24,
}) {
  if (eligible.length <= max) return List<Profile>.from(eligible);
  final seen = <String>{};
  final out = <Profile>[];

  void add(Profile? p) {
    if (p == null || out.length >= max) return;
    if (!seen.add(p.id)) return;
    out.add(p);
  }

  Profile? byId(String? id) {
    if (id == null) return null;
    for (final p in eligible) {
      if (p.id == id) return p;
    }
    return null;
  }

  add(byId(lastWinnerId));
  if (favoriteCountry != null || preferredProtocol != null) {
    for (final p in eligible) {
      if (p.countryCode == favoriteCountry && p.protocol == preferredProtocol) {
        add(p);
        break;
      }
    }
    for (final p in eligible) {
      if (p.protocol == preferredProtocol) {
        add(p);
        break;
      }
    }
    for (final p in eligible) {
      if (p.countryCode == favoriteCountry) {
        add(p);
        break;
      }
    }
  }
  if (countryCode != null && countryCode.isNotEmpty) {
    // Reserve room for other transports and destinations. Large subscriptions
    // often list one country first; filling the pool here hides every fallback.
    final countryLimit = max <= 2 ? 1 : max ~/ 3;
    var addedCountry = 0;
    for (final p in eligible) {
      if (p.countryCode != countryCode || seen.contains(p.id)) continue;
      add(p);
      if (++addedCountry >= countryLimit) break;
    }
  }

  final buckets = <TransportFamily, List<Profile>>{
    for (final f in TransportFamily.values) f: [],
  };
  final preferredCountryRemainder = <TransportFamily, List<Profile>>{
    for (final f in TransportFamily.values) f: [],
  };
  for (final p in eligible) {
    if (seen.contains(p.id)) continue;
    final family = transportFamilyOf(p);
    if (countryCode != null &&
        countryCode.isNotEmpty &&
        p.countryCode == countryCode) {
      preferredCountryRemainder[family]!.add(p);
    } else {
      buckets[family]!.add(p);
    }
  }
  for (final family in TransportFamily.values) {
    buckets[family]!.addAll(preferredCountryRemainder[family]!);
  }

  var progressed = true;
  while (out.length < max && progressed) {
    progressed = false;
    for (final f in TransportFamily.values) {
      final bucket = buckets[f]!;
      if (bucket.isEmpty) continue;
      add(bucket.removeAt(0));
      progressed = true;
      if (out.length >= max) return out;
    }
  }
  return out;
}
