import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/models/subscription.dart';

/// Interleave sources according to their configured shares before shortlisting.
/// Empty or filtered-out sources never reserve slots.
List<Profile> distributeSmartCandidates(
  List<Profile> eligible,
  List<Subscription> subscriptions,
) {
  final eligibleIds = {for (final p in eligible) p.id};
  final groups = <String, List<Profile>>{};
  final weights = <String, int>{};
  for (final sub in subscriptions) {
    final nodes = sub.profiles.where((p) => eligibleIds.contains(p.id)).toList();
    if (nodes.isEmpty || sub.smartQuota <= 0) continue;
    groups[sub.id] = nodes;
    weights[sub.id] = sub.smartQuota;
  }
  if (groups.isEmpty) return eligible;
  final output = <Profile>[];
  final seen = <String>{};
  final credit = {for (final id in groups.keys) id: 0};
  while (groups.values.any((nodes) => nodes.isNotEmpty)) {
    final active = groups.keys.where((id) => groups[id]!.isNotEmpty).toList();
    final total = active.fold<int>(0, (sum, id) => sum + weights[id]!);
    for (final id in active) {
      credit[id] = credit[id]! + weights[id]!;
    }
    active.sort((a, b) => credit[b]!.compareTo(credit[a]!));
    final chosen = active.first;
    credit[chosen] = credit[chosen]! - total;
    final node = groups[chosen]!.removeAt(0);
    if (seen.add(node.id)) output.add(node);
  }
  // A zero-share source is excluded from automatic selection while other
  // sources are available. Manual selection still sees its nodes.
  return output;
}
