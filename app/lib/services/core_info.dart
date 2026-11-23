/// One bundled engine as the native side reports it.
///
/// [declared] comes from the generated [CoreVersions] table (`.github/
/// versions.env`), [bundled] from the marker file written next to the actual
/// binary. They diverged in practice, so both are shown and compared.
class CoreInfo {
  const CoreInfo({
    required this.id,
    required this.label,
    required this.lib,
    required this.present,
    required this.declared,
    required this.bundled,
  });

  final String id;
  final String label;
  final String lib;
  final bool present;
  final String declared;
  final String bundled;

  bool get hasBundled => bundled.isNotEmpty;

  /// True when the shipped binary is a different build than the one the app
  /// claims to bundle. Only meaningful when both sides are known.
  bool get versionDrift {
    if (!hasBundled || declared.isEmpty) return false;
    final a = _versionToken(declared);
    final b = _versionToken(bundled);
    if (a != null && b != null) {
      return !a.startsWith(b) && !b.startsWith(a);
    }
    // No dotted version on one side (commit hashes for olcRTC / OpenFlux).
    final x = _norm(declared);
    final y = _norm(bundled);
    if (x.isEmpty || y.isEmpty) return false;
    return !x.startsWith(y) && !y.startsWith(x);
  }

  /// First dotted version inside a label such as
  /// `sing-box v1.14.4 (Thujia XHTTP)` → `1.14.4`.
  static String? _versionToken(String raw) {
    final match = RegExp(r'\d+(?:\.\d+)+').firstMatch(raw);
    return match?.group(0);
  }

  static String _norm(String raw) =>
      raw.trim().toLowerCase().replaceAll(RegExp(r'[^0-9a-z.]'), '');

  static CoreInfo? fromMap(Map<dynamic, dynamic> raw) {
    final id = '${raw['id'] ?? ''}'.trim();
    if (id.isEmpty) return null;
    return CoreInfo(
      id: id,
      label: '${raw['label'] ?? id}'.trim(),
      lib: '${raw['lib'] ?? ''}'.trim(),
      present: raw['present'] == true,
      declared: '${raw['declared'] ?? ''}'.trim(),
      bundled: '${raw['bundled'] ?? ''}'.trim(),
    );
  }

  static List<CoreInfo> fromList(Object? raw) {
    if (raw is! List) return const [];
    final out = <CoreInfo>[];
    for (final row in raw) {
      if (row is! Map) continue;
      final info = fromMap(row);
      if (info != null) out.add(info);
    }
    return out;
  }
}
