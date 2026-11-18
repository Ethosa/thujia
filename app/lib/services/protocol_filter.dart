import 'package:vpn_mastery/models/profile.dart';

/// How the server list (and auto-connect) treats protocols.
enum ProtocolFilterMode {
  /// No protocol constraint.
  any,

  /// Whitelist: only [protocolSelection].
  only,

  /// Blacklist: everything except [protocolSelection].
  except,
}

extension ProtocolFilterModeX on ProtocolFilterMode {
  String get prefsValue => name;

  static ProtocolFilterMode fromPrefs(String? raw) {
    return ProtocolFilterMode.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => ProtocolFilterMode.any,
    );
  }

  bool allows(ProxyProtocol protocol, Set<ProxyProtocol> selected) {
    return switch (this) {
      ProtocolFilterMode.any => true,
      ProtocolFilterMode.only => selected.contains(protocol),
      ProtocolFilterMode.except => !selected.contains(protocol),
    };
  }
}

class ProtocolFilterSnapshot {
  const ProtocolFilterSnapshot(this.mode, this.selected);

  final ProtocolFilterMode mode;
  final Set<ProxyProtocol> selected;
}

class ProtocolFilterPrefs {
  static Set<ProxyProtocol> parseNames(Iterable<String>? names) {
    if (names == null) return {};
    final out = <ProxyProtocol>{};
    for (final raw in names) {
      for (final e in ProxyProtocol.values) {
        if (e.name == raw && e != ProxyProtocol.unknown) {
          out.add(e);
          break;
        }
      }
    }
    return out;
  }

  /// New keys win. A single legacy `protocolFilter` name becomes `only`.
  static ProtocolFilterSnapshot load({
    String? modeRaw,
    List<String>? names,
    String? legacySingle,
  }) {
    if (modeRaw != null && modeRaw.isNotEmpty) {
      return ProtocolFilterSnapshot(
        ProtocolFilterModeX.fromPrefs(modeRaw),
        parseNames(names),
      );
    }
    if (legacySingle != null && legacySingle.isNotEmpty) {
      final parsed = parseNames([legacySingle]);
      if (parsed.isNotEmpty) {
        return ProtocolFilterSnapshot(ProtocolFilterMode.only, parsed);
      }
    }
    return const ProtocolFilterSnapshot(ProtocolFilterMode.any, {});
  }
}
