import 'dart:convert';

import 'package:vpn_mastery/models/profile.dart';

class ReserveNode {
  const ReserveNode({required this.profileId, required this.fingerprint,
    required this.verifiedAt, required this.latencyMs, this.failure});
  final String profileId;
  final String fingerprint;
  final DateTime verifiedAt;
  final int? latencyMs;
  final String? failure;

  Map<String, dynamic> toJson() => {
    'id': profileId, 'fingerprint': fingerprint,
    'verifiedAt': verifiedAt.toIso8601String(), 'latencyMs': latencyMs,
    if (failure != null) 'failure': failure,
  };

  static ReserveNode? fromJson(dynamic value) {
    if (value is! Map) return null;
    final at = DateTime.tryParse('${value['verifiedAt'] ?? ''}');
    if (at == null || value['id'] is! String || value['fingerprint'] is! String) return null;
    return ReserveNode(profileId: value['id'] as String,
      fingerprint: value['fingerprint'] as String, verifiedAt: at,
      latencyMs: (value['latencyMs'] as num?)?.toInt(),
      failure: value['failure'] as String?);
  }
}

String reserveFingerprint(Profile profile) =>
    profile.rawUri?.trim() ?? '${profile.protocol.name}|${profile.server}|${profile.serverPort}|${jsonEncode(profile.outbound)}';

List<ReserveNode> validReserve(Iterable<ReserveNode> nodes,
    Iterable<Profile> profiles, DateTime now) {
  return reserveEntries(nodes, profiles, now)
      .where((node) => node.failure == null).toList();
}

List<ReserveNode> reserveEntries(Iterable<ReserveNode> nodes,
    Iterable<Profile> profiles, DateTime now) {
  final byId = {for (final p in profiles) p.id: p};
  return nodes.where((n) {
    final profile = byId[n.profileId];
    return profile != null &&
        n.fingerprint == reserveFingerprint(profile) &&
        now.difference(n.verifiedAt) < const Duration(hours: 6) &&
        !n.verifiedAt.isAfter(now);
  }).take(8).toList();
}

String encodeReserve(Map<String, List<ReserveNode>> nodes) => jsonEncode({
  for (final entry in nodes.entries)
    entry.key: [for (final node in entry.value) node.toJson()],
});

Map<String, List<ReserveNode>> decodeReserve(String? raw) {
  if (raw == null) return {};
  try {
    final value = jsonDecode(raw);
    if (value is! Map) return {};
    return {
      for (final entry in value.entries)
        if (entry.value is List)
          '${entry.key}': [
            for (final item in entry.value as List)
              if (ReserveNode.fromJson(item) case final node?) node,
          ],
    };
  } catch (_) { return {}; }
}
