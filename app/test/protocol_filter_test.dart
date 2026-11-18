import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/protocol_filter.dart';

void main() {
  test('any allows every protocol', () {
    expect(
      ProtocolFilterMode.any.allows(ProxyProtocol.vless, const {}),
      isTrue,
    );
    expect(
      ProtocolFilterMode.any.allows(ProxyProtocol.hysteria2, {
        ProxyProtocol.vless,
      }),
      isTrue,
    );
  });

  test('only is a whitelist', () {
    const selected = {ProxyProtocol.vless, ProxyProtocol.trojan};
    expect(
      ProtocolFilterMode.only.allows(ProxyProtocol.vless, selected),
      isTrue,
    );
    expect(
      ProtocolFilterMode.only.allows(ProxyProtocol.hysteria2, selected),
      isFalse,
    );
    expect(ProtocolFilterMode.only.allows(ProxyProtocol.trojan, const {}), isFalse);
  });

  test('except is a blacklist', () {
    const selected = {ProxyProtocol.hysteria2};
    expect(
      ProtocolFilterMode.except.allows(ProxyProtocol.vless, selected),
      isTrue,
    );
    expect(
      ProtocolFilterMode.except.allows(ProxyProtocol.hysteria2, selected),
      isFalse,
    );
    expect(
      ProtocolFilterMode.except.allows(ProxyProtocol.vless, const {}),
      isTrue,
    );
  });

  test('load prefers new keys over legacy single protocol', () {
    final snap = ProtocolFilterPrefs.load(
      modeRaw: 'except',
      names: ['hysteria2', 'naive'],
      legacySingle: 'vless',
    );
    expect(snap.mode, ProtocolFilterMode.except);
    expect(snap.selected, {
      ProxyProtocol.hysteria2,
      ProxyProtocol.naive,
    });
  });

  test('load migrates legacy protocolFilter to only', () {
    final snap = ProtocolFilterPrefs.load(legacySingle: 'vmess');
    expect(snap.mode, ProtocolFilterMode.only);
    expect(snap.selected, {ProxyProtocol.vmess});
  });

  test('load ignores unknown legacy names', () {
    final snap = ProtocolFilterPrefs.load(legacySingle: 'unknown');
    expect(snap.mode, ProtocolFilterMode.any);
    expect(snap.selected, isEmpty);
  });
}
