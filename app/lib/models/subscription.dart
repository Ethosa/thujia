import 'dart:convert';

import 'package:vpn_mastery/features/subscription/subscription_userinfo.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/models/proxy_group.dart';

/// Isolate-safe parse of the prefs blob.
///
/// One corrupt node used to abort the whole decode, and `AppState.load()`
/// answered that by wiping every subscription (the user silently lost all of
/// them). Bad entries are now skipped one by one.
List<Subscription> decodeSubscriptionsJson(String raw) {
  final list = jsonDecode(raw);
  if (list is! List) return const [];
  final out = <Subscription>[];
  for (final e in list) {
    if (e is! Map) continue;
    try {
      final sub = Subscription.fromJson(Map<String, dynamic>.from(e));
      if (sub.id.isEmpty) continue;
      out.add(sub);
    } catch (_) {
      // Skip the broken subscription, keep the rest.
    }
  }
  return out;
}

Profile? _decodeStoredProfile(Object? raw) {
  if (raw is! Map) return null;
  try {
    final p = Profile.fromJson(Map<String, dynamic>.from(raw));
    return p.id.isEmpty ? null : p;
  } catch (_) {
    return null;
  }
}

List<Profile> _decodeStoredProfiles(Object? raw) {
  if (raw is! List) return <Profile>[];
  return [for (final e in raw) ?_decodeStoredProfile(e)];
}

List<ProxyGroup> _decodeStoredGroups(Object? raw) {
  if (raw is! List) return <ProxyGroup>[];
  final out = <ProxyGroup>[];
  for (final e in raw) {
    if (e is! Map) continue;
    try {
      final g = ProxyGroup.fromJson(Map<String, dynamic>.from(e));
      if (g.usable) out.add(g);
    } catch (_) {
      // Skip one broken group, keep the rest.
    }
  }
  return out;
}

class Subscription {
  Subscription({
    required this.id,
    required this.name,
    required this.url,
    required this.profiles,
    this.groups = const [],
    this.updatedAt,
    this.isLocal = false,
    this.userinfo,
    this.mirrors = const [],
    this.smartQuota = 100,
    this.updateIntervalHours,
  });

  final String id;
  String name;
  String url;
  List<Profile> profiles;

  /// Selector / url-test / fallback / load-balance groups from the panel.
  /// Empty for plain base64 subscriptions.
  List<ProxyGroup> groups;
  DateTime? updatedAt;
  SubscriptionUserinfo? userinfo;
  List<String> mirrors;
  int smartQuota;

  /// Refresh period the panel asked for (`Profile-Update-Interval`).
  int? updateIntervalHours;

  /// Manual collection of share links (not refreshed from a remote URL).
  bool isLocal;

  int get nodeCount => profiles.length;

  /// One string for a friend: remote subscription URL, otherwise node links.
  String friendShareText() {
    final remote = url.trim();
    if (!isLocal &&
        remote.isNotEmpty &&
        !remote.startsWith('local:') &&
        (remote.contains('://') || remote.startsWith('http'))) {
      return remote;
    }
    return exportShareLinks();
  }

  /// Newline-separated share links for clipboard / QR / friends.
  String exportShareLinks() {
    final lines = <String>[];
    for (final p in profiles) {
      final raw = p.rawUri?.trim();
      if (raw != null && raw.isNotEmpty) lines.add(raw);
    }
    return lines.join('\n');
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'url': url,
    'profiles': profiles.map((e) => e.toJson()).toList(),
    if (groups.isNotEmpty) 'groups': groups.map((e) => e.toJson()).toList(),
    'updatedAt': updatedAt?.toIso8601String(),
    'isLocal': isLocal,
    'mirrors': mirrors,
    'smartQuota': smartQuota,
    if (updateIntervalHours != null) 'updateIntervalHours': updateIntervalHours,
    if (userinfo != null) 'userinfo': userinfo!.toJson(),
  };

  factory Subscription.fromJson(Map<String, dynamic> json) => Subscription(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? 'Subscription',
    url: json['url'] as String? ?? '',
    // MTProto was never a system VPN — drop leftovers from older builds.
    profiles: _decodeStoredProfiles(
      json['profiles'],
    ).where((p) => p.protocol != ProxyProtocol.mtproto).toList(),
    groups: _decodeStoredGroups(json['groups']),
    updatedAt: json['updatedAt'] != null
        ? DateTime.tryParse(json['updatedAt'] as String)
        : null,
    isLocal:
        json['isLocal'] == true ||
        (json['url'] as String? ?? '').startsWith('local:'),
    userinfo: json['userinfo'] is Map
        ? SubscriptionUserinfo.fromJson(
            Map<String, dynamic>.from(json['userinfo'] as Map),
          )
        : null,
    mirrors: (json['mirrors'] as List? ?? const [])
        .whereType<String>()
        .toList(),
    smartQuota:
        (json['smartQuota'] as num?)?.toInt().clamp(0, 100).toInt() ?? 100,
    updateIntervalHours: (json['updateIntervalHours'] as num?)
        ?.toInt()
        .clamp(1, 720)
        .toInt(),
  );
}
