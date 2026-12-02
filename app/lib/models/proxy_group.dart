/// A named group from a Clash / sing-box / Xray subscription.
///
/// Members are raw names or tags. They can point at another group; the
/// resolver expands nested groups at runtime so a refresh does not break
/// stable profile ids.
enum ProxyGroupType { select, urlTest, fallback, loadBalance, unknown }

extension ProxyGroupTypeX on ProxyGroupType {
  String get wireValue => switch (this) {
    ProxyGroupType.select => 'select',
    ProxyGroupType.urlTest => 'url-test',
    ProxyGroupType.fallback => 'fallback',
    ProxyGroupType.loadBalance => 'load-balance',
    ProxyGroupType.unknown => 'unknown',
  };

  static ProxyGroupType fromWire(String raw) =>
      switch (raw.trim().toLowerCase()) {
        'select' || 'selector' => ProxyGroupType.select,
        'url-test' || 'urltest' || 'leastping' => ProxyGroupType.urlTest,
        'fallback' => ProxyGroupType.fallback,
        'load-balance' ||
        'loadbalance' ||
        'roundrobin' ||
        'round-robin' ||
        'random' => ProxyGroupType.loadBalance,
        _ => ProxyGroupType.unknown,
      };
}

class ProxyGroup {
  ProxyGroup({
    required this.name,
    required this.type,
    required this.members,
    this.url,
    this.intervalSeconds,
    this.toleranceMs,
    this.selected,
  });

  final String name;
  final ProxyGroupType type;

  /// Raw member names/tags. Nested group names are allowed.
  final List<String> members;

  /// health-check URL from the panel, when it sent one.
  final String? url;
  final int? intervalSeconds;
  final int? toleranceMs;

  /// Last chosen member for a `select` group. Persisted with the subscription.
  String? selected;

  Map<String, dynamic> toJson() => {
    'name': name,
    'type': type.wireValue,
    'members': members,
    if (url != null && url!.isNotEmpty) 'url': url,
    if (intervalSeconds != null) 'interval': intervalSeconds,
    if (toleranceMs != null) 'tolerance': toleranceMs,
    if (selected != null && selected!.isNotEmpty) 'selected': selected,
  };

  factory ProxyGroup.fromJson(Map<String, dynamic> json) => ProxyGroup(
    name: '${json['name'] ?? ''}',
    type: ProxyGroupTypeX.fromWire('${json['type'] ?? ''}'),
    members: (json['members'] as List? ?? const [])
        .map((e) => '$e'.trim())
        .where((e) => e.isNotEmpty)
        .toList(),
    url: json['url'] as String?,
    intervalSeconds: (json['interval'] as num?)?.toInt(),
    toleranceMs: (json['tolerance'] as num?)?.toInt(),
    selected: json['selected'] as String?,
  );

  bool get usable =>
      name.isNotEmpty && members.isNotEmpty && type != ProxyGroupType.unknown;
}
