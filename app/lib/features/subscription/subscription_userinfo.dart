/// Clash / V2Ray `subscription-userinfo` header.
class SubscriptionUserinfo {
  const SubscriptionUserinfo({
    this.upload,
    this.download,
    this.total,
    this.expire,
  });

  final int? upload;
  final int? download;
  final int? total;
  final DateTime? expire;

  int get used => (upload ?? 0) + (download ?? 0);

  bool get hasQuota => total != null && total! > 0;

  bool get hasExpire => expire != null;

  bool get isExpired {
    final e = expire;
    if (e == null) return false;
    return !e.isAfter(DateTime.now());
  }

  int? get daysLeft {
    final e = expire;
    if (e == null) return null;
    final d = e.difference(DateTime.now()).inDays;
    return d < 0 ? 0 : d;
  }

  Map<String, dynamic> toJson() => {
        if (upload != null) 'upload': upload,
        if (download != null) 'download': download,
        if (total != null) 'total': total,
        if (expire != null) 'expire': expire!.millisecondsSinceEpoch ~/ 1000,
      };

  factory SubscriptionUserinfo.fromJson(Map<String, dynamic>? json) {
    if (json == null || json.isEmpty) return const SubscriptionUserinfo();
    return SubscriptionUserinfo(
      upload: (json['upload'] as num?)?.toInt(),
      download: (json['download'] as num?)?.toInt(),
      total: (json['total'] as num?)?.toInt(),
      expire: _expireFrom(json['expire']),
    );
  }

  static SubscriptionUserinfo? parse(String? raw) {
    if (raw == null) return null;
    final text = raw.trim();
    if (text.isEmpty) return null;
    int? upload;
    int? download;
    int? total;
    DateTime? expire;
    for (final part in text.split(';')) {
      final kv = part.split('=');
      if (kv.length < 2) continue;
      final key = kv.first.trim().toLowerCase();
      final value = kv.sublist(1).join('=').trim();
      if (value.isEmpty) continue;
      switch (key) {
        case 'upload':
          upload = int.tryParse(value);
        case 'download':
          download = int.tryParse(value);
        case 'total':
          total = int.tryParse(value);
        case 'expire':
          expire = _expireFrom(value);
      }
    }
    if (upload == null &&
        download == null &&
        total == null &&
        expire == null) {
      return null;
    }
    return SubscriptionUserinfo(
      upload: upload,
      download: download,
      total: total,
      expire: expire,
    );
  }

  static DateTime? _expireFrom(Object? raw) {
    if (raw == null) return null;
    if (raw is DateTime) return raw;
    final n = raw is num ? raw.toInt() : int.tryParse('$raw');
    if (n == null || n <= 0) return null;
    if (n > 1000000000000) {
      return DateTime.fromMillisecondsSinceEpoch(n);
    }
    return DateTime.fromMillisecondsSinceEpoch(n * 1000);
  }
}
