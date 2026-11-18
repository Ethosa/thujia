import 'dart:convert';

const kSessionHistoryCap = 50;

/// Finished VPN session stored on disk (no proxy host / IP).
class SessionRecord {
  const SessionRecord({
    required this.id,
    required this.startMs,
    required this.endMs,
    required this.nodeName,
    required this.protocol,
    this.countryCode,
    this.rxBytes = 0,
    this.txBytes = 0,
    this.pingMs,
  });

  final String id;
  final int startMs;
  final int endMs;
  final String nodeName;
  final String protocol;
  final String? countryCode;
  final int rxBytes;
  final int txBytes;
  final int? pingMs;

  Duration get duration =>
      Duration(milliseconds: (endMs - startMs).clamp(0, 1 << 30));

  int get totalBytes => rxBytes + txBytes;

  Map<String, dynamic> toJson() => {
        'id': id,
        'startMs': startMs,
        'endMs': endMs,
        'nodeName': nodeName,
        'protocol': protocol,
        if (countryCode != null) 'countryCode': countryCode,
        'rxBytes': rxBytes,
        'txBytes': txBytes,
        if (pingMs != null) 'pingMs': pingMs,
      };

  factory SessionRecord.fromJson(Map<String, dynamic> json) {
    return SessionRecord(
      id: '${json['id'] ?? ''}',
      startMs: (json['startMs'] as num?)?.toInt() ?? 0,
      endMs: (json['endMs'] as num?)?.toInt() ?? 0,
      nodeName: '${json['nodeName'] ?? ''}',
      protocol: '${json['protocol'] ?? ''}',
      countryCode: json['countryCode'] == null
          ? null
          : '${json['countryCode']}',
      rxBytes: (json['rxBytes'] as num?)?.toInt() ?? 0,
      txBytes: (json['txBytes'] as num?)?.toInt() ?? 0,
      pingMs: (json['pingMs'] as num?)?.toInt(),
    );
  }
}

List<SessionRecord> decodeSessionHistoryJson(String? raw) {
  if (raw == null || raw.isEmpty) return const [];
  try {
    final list = jsonDecode(raw);
    if (list is! List) return const [];
    return [
      for (final e in list)
        if (e is Map)
          SessionRecord.fromJson(Map<String, dynamic>.from(e)),
    ];
  } catch (_) {
    return const [];
  }
}

String encodeSessionHistoryJson(List<SessionRecord> rows) =>
    jsonEncode([for (final r in rows) r.toJson()]);

List<SessionRecord> pushSessionRecord(
  List<SessionRecord> prev,
  SessionRecord next, {
  int cap = kSessionHistoryCap,
}) {
  final out = [next, ...prev];
  if (out.length <= cap) return out;
  return out.sublist(0, cap);
}
