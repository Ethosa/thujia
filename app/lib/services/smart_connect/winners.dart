import 'dart:convert';
import 'dart:io';

import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/services/smart_connect/transport_family.dart';

class SmartConnectWinner {
  const SmartConnectWinner({required this.profileId, required this.family});

  final String profileId;
  final TransportFamily family;

  Map<String, String> toJson() => {
    'profileId': profileId,
    'family': family.wireName,
  };

  factory SmartConnectWinner.fromJson(Map<String, dynamic> json) {
    return SmartConnectWinner(
      profileId: '${json['profileId'] ?? ''}',
      family: TransportFamilyX.fromWire('${json['family'] ?? ''}'),
    );
  }
}

String smartNetworkKey() {
  if (isDesktopHost) {
    try {
      final host = Platform.localHostname.trim();
      if (host.isNotEmpty) return 'desktop:$host';
    } catch (_) {}
    return 'desktop';
  }
  return 'android';
}

Map<String, SmartConnectWinner> decodeSmartWinners(String? raw) {
  if (raw == null || raw.isEmpty) return {};
  try {
    final json = jsonDecode(raw);
    if (json is! Map) return {};
    final out = <String, SmartConnectWinner>{};
    for (final e in json.entries) {
      final value = e.value;
      if (value is! Map) continue;
      final winner = SmartConnectWinner.fromJson(
        Map<String, dynamic>.from(value),
      );
      if (winner.profileId.isEmpty) continue;
      out['${e.key}'] = winner;
    }
    return out;
  } catch (_) {
    return {};
  }
}

String encodeSmartWinners(Map<String, SmartConnectWinner> winners) {
  return jsonEncode({for (final e in winners.entries) e.key: e.value.toJson()});
}
