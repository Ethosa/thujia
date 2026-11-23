import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/features/vpn/core_router.dart';
import 'package:vpn_mastery/services/smart_connect/path_metrics.dart';
import 'package:vpn_mastery/services/smart_connect/preferences.dart';

class SmartAttempt {
  const SmartAttempt(this.profile, {this.fragment = false});

  final Profile profile;
  final bool fragment;

  String get key => '${profile.id}|$fragment';
}

/// Same host, different stream transport — a cheap protocol ladder step.
List<Profile> siblingTransports(Profile profile, Iterable<Profile> all) {
  final host = profile.server.trim().toLowerCase();
  if (host.isEmpty) return const [];
  final stream = profile.streamTransport;
  final out = <Profile>[];
  for (final p in all) {
    if (p.id == profile.id) continue;
    if (p.server.trim().toLowerCase() != host) continue;
    if (p.streamTransport == stream && p.protocol == profile.protocol) {
      continue;
    }
    out.add(p);
  }
  return out;
}

/// At most [maxStarts] TUN starts. Held node never yields to another server.
List<SmartAttempt> buildSmartAttempts({
  required List<ScoredCandidate> ranked,
  required List<Profile> eligible,
  Profile? held,
  bool dpiLikely = false,
  int maxStarts = 4,
}) {
  final attempts = <SmartAttempt>[];
  final seen = <String>{};

  void add(Profile profile, {bool fragment = false}) {
    if (attempts.length >= maxStarts) return;
    final next = SmartAttempt(profile, fragment: fragment);
    if (!seen.add(next.key)) return;
    attempts.add(next);
  }

  void addFragmentRetry(Profile profile) {
    if (!dpiLikely ||
        maxStarts < 2 ||
        CoreRouter.autoCoreFor(profile) != VpnCoreId.xray) {
      return;
    }
    if (attempts.length >= maxStarts) {
      seen.remove(attempts.removeLast().key);
    }
    add(profile, fragment: true);
  }

  if (held != null) {
    add(held);
    for (final sib in siblingTransports(held, eligible).take(2)) {
      add(sib);
    }
    addFragmentRetry(held);
    return attempts;
  }

  for (final c in ranked) {
    if (isKernelUdpTunnel(c.profile)) continue;
    if (!c.sample.alive && attempts.isNotEmpty) continue;
    if (c.profile.isPlainTcpProxy &&
        attempts.any((a) => !a.profile.isPlainTcpProxy)) {
      continue;
    }
    add(c.profile);
    for (final sib in siblingTransports(c.profile, eligible).take(1)) {
      // Don't fall from gRPC/WS to the same-host VLESS TCP just because
      // the TCP port handshake was 20ms.
      if (sib.isPlainTcpProxy && !c.profile.isPlainTcpProxy) continue;
      if (isModernSmartProtocol(c.profile.protocol) &&
          !isModernSmartProtocol(sib.protocol)) {
        continue;
      }
      if (isKernelUdpTunnel(sib)) continue;
      add(sib);
    }
    if (attempts.length >= maxStarts) break;
  }
  if (attempts.length < maxStarts) {
    for (final c in ranked) {
      if (!isKernelUdpTunnel(c.profile)) continue;
      add(c.profile);
      if (attempts.length >= maxStarts) break;
    }
  }
  if (attempts.isEmpty && ranked.isNotEmpty) {
    add(ranked.first.profile);
  }
  if (attempts.isNotEmpty) addFragmentRetry(attempts.first.profile);
  return attempts;
}
