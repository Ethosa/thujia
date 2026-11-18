import 'dart:convert';

/// Temporary, per-network quarantine for nodes that failed a real tunnel test.
class SmartCooldowns {
  SmartCooldowns([Map<String, int>? entries]) : _until = entries ?? {};

  final Map<String, int> _until;
  static const durations = [
    Duration(minutes: 2),
    Duration(minutes: 5),
    Duration(minutes: 15),
    Duration(hours: 1),
  ];

  String _key(String network, String profileId) => '$network|$profileId';

  bool contains(String network, String profileId, DateTime now) {
    final key = _key(network, profileId);
    final until = _until[key];
    if (until == null) return false;
    if (until > now.millisecondsSinceEpoch) return true;
    _until.remove(key);
    return false;
  }

  DateTime? expires(String network, String profileId, DateTime now) {
    if (!contains(network, profileId, now)) return null;
    return DateTime.fromMillisecondsSinceEpoch(
      _until[_key(network, profileId)]!,
    );
  }

  void fail(
    String network,
    String profileId,
    int consecutiveFailures,
    DateTime now,
  ) {
    final index = (consecutiveFailures - 1).clamp(0, durations.length - 1);
    _until[_key(network, profileId)] = now
        .add(durations[index])
        .millisecondsSinceEpoch;
    if (_until.length > 1000) {
      _until.remove(_until.keys.first);
    }
  }

  void success(String network, String profileId) =>
      _until.remove(_key(network, profileId));

  void clear() => _until.clear();

  String encode() => jsonEncode(_until);

  static SmartCooldowns decode(String? raw) {
    try {
      final value = jsonDecode(raw ?? '');
      if (value is! Map) return SmartCooldowns();
      return SmartCooldowns({
        for (final entry in value.entries)
          if (entry.value is num) '${entry.key}': (entry.value as num).toInt(),
      });
    } catch (_) {
      return SmartCooldowns();
    }
  }
}
