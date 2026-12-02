import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/models/proxy_group.dart';

/// Expands a group into leaf profiles. Nested groups are followed, cycles are
/// cut, and names are matched case-sensitively (Clash/sing-box tags are unique).
List<Profile> resolveProxyGroupMembers({
  required ProxyGroup group,
  required List<ProxyGroup> allGroups,
  required List<Profile> profiles,
}) {
  final byName = <String, Profile>{};
  for (final p in profiles) {
    byName.putIfAbsent(p.name, () => p);
  }
  final byGroup = <String, ProxyGroup>{};
  for (final g in allGroups) {
    byGroup.putIfAbsent(g.name, () => g);
  }
  final out = <Profile>[];
  final seenProfiles = <String>{};
  final seenGroups = <String>{};

  void add(String rawName, int depth) {
    final name = rawName.trim();
    if (name.isEmpty || depth > 8 || !seenGroups.add(name)) return;
    final nested = byGroup[name];
    if (nested != null) {
      for (final member in nested.members) {
        add(member, depth + 1);
      }
      return;
    }
    final profile = byName[name];
    if (profile != null && seenProfiles.add(profile.id)) out.add(profile);
  }

  for (final member in group.members) {
    add(member, 0);
  }
  return out;
}
