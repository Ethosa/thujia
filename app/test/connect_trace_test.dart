import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/features/vpn/core_router.dart';
import 'package:vpn_mastery/l10n/app_strings.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/connect_narration.dart';
import 'package:vpn_mastery/services/connect_trace.dart';

void main() {
  test('olcRTC wait step is Handshake, not TUN', () {
    final t = ConnectTrace.start(core: VpnCoreId.olcrtc, host: 'room:443');
    expect(t.waitLabel, 'Handshake');
  });

  test('mihomo wait step is SOCKS', () {
    expect(
      ConnectTrace.start(core: VpnCoreId.mihomo, host: 'h:443').waitLabel,
      'SOCKS',
    );
  });

  test('activate then complete walks start → handshake', () {
    var t = ConnectTrace.start(core: VpnCoreId.xray, host: 'h:443');
    t = t.activate(
      ConnectStepId.start,
      log: const ConnectLogLine(tag: 'Xray', text: 'start'),
    );
    expect(t.activeId, ConnectStepId.start);
    t = t.complete(ConnectStepId.start);
    t = t.activate(ConnectStepId.handshake);
    expect(t.step(ConnectStepId.start).phase, ConnectStepPhase.done);
    expect(t.activeId, ConnectStepId.handshake);
    expect(t.waitLabel, 'SOCKS');
  });

  test('failActive marks the handshake step', () {
    var t = ConnectTrace.start(core: VpnCoreId.olcrtc, host: 'h');
    t = t.activate(ConnectStepId.handshake);
    t = t.failActive(line: 'timeout');
    expect(t.failedId, ConnectStepId.handshake);
    expect(t.lines.last.text, 'timeout');
    expect(t.lines.last.kind, ConnectLogKind.error);
  });

  test('finishSuccess completes leftovers', () {
    var t = ConnectTrace.start(core: VpnCoreId.amneziaWg, host: 'h');
    t = t.activate(ConnectStepId.start);
    t = t.complete(ConnectStepId.start);
    t = t.finishSuccess();
    expect(t.allDone, isTrue);
    expect(t.failedId, isNull);
  });

  test('ensureHandshakeWaiting does not duplicate if already waiting', () {
    var t = ConnectTrace.start(core: VpnCoreId.xray, host: 'h:443');
    t = t.ensureHandshakeWaiting(
      log: const ConnectLogLine(tag: 'Xray', text: 'wait SOCKS'),
    );
    expect(t.step(ConnectStepId.start).phase, ConnectStepPhase.done);
    expect(t.activeId, ConnectStepId.handshake);
    final again = t.ensureHandshakeWaiting(
      log: const ConnectLogLine(tag: 'Xray', text: 'again'),
    );
    expect(again.lines.length, t.lines.length);
  });

  test('lines keep the last twelve', () {
    var t = ConnectTrace.start(core: VpnCoreId.xray, host: 'h');
    for (var i = 0; i < 14; i++) {
      t = t.addLog(ConnectLogLine(tag: 'Xray', text: 'L$i'));
    }
    expect(t.lines.length, 12);
    expect(t.lines.first.text, 'L2');
    expect(t.lines.last.text, 'L13');
  });

  test('default trace stays start handshake ready', () {
    final t = ConnectTrace.start(core: VpnCoreId.xray, host: 'h:443');
    expect(t.isSmart, isFalse);
    expect(
      t.steps.map((s) => s.id),
      [
        ConnectStepId.start,
        ConnectStepId.handshake,
        ConnectStepId.ready,
      ],
    );
  });

  test('smart trace uses probe pick handshake ready', () {
    final t = ConnectTrace.start(
      core: VpnCoreId.xray,
      host: 'h:443',
      smart: true,
    );
    expect(t.isSmart, isTrue);
    expect(
      t.steps.map((s) => s.id),
      [
        ConnectStepId.probe,
        ConnectStepId.pick,
        ConnectStepId.handshake,
        ConnectStepId.ready,
      ],
    );
    expect(t.hasStep(ConnectStepId.start), isFalse);
  });

  test('olcRTC narration asks for another client, not TUN', () {
    final profile = Profile(
      id: '1',
      name: 'telemost',
      protocol: ProxyProtocol.olcrtc,
      server: '79742377589067',
      serverPort: 443,
      outbound: const {'transport': 'vp8channel', 'provider': 'telemost'},
    );
    final n = ConnectNarration(
      AppStrings(AppLocale.ru),
      profile,
      VpnCoreId.olcrtc,
    );
    expect(n.mode().text, contains('OLCRTC'));
    expect(n.node().text, contains('79742377589067'));
    expect(n.waiting().text.toLowerCase(), contains('второй клиент'));
    expect(n.waiting().text.toLowerCase(), isNot(contains('tun')));
    expect(n.starting().text, contains('olcRTC'));
  });

  test('smart narration covers probe pick verify', () {
    final profile = Profile(
      id: '1',
      name: 'NL VLESS',
      protocol: ProxyProtocol.vless,
      server: 'nl.example.com',
      serverPort: 443,
      outbound: const {'type': 'vless'},
    );
    final n = ConnectNarration(
      AppStrings(AppLocale.en),
      profile,
      VpnCoreId.xray,
    );
    expect(n.probing().text.toLowerCase(), contains('network'));
    expect(n.picked('NL VLESS', '42 ms').text, contains('NL VLESS'));
    expect(n.verifying().text.toLowerCase(), contains('tunnel'));
    expect(n.verified().text.toLowerCase(), contains('tunnel'));
    expect(n.up().text.toLowerCase(), contains('tunnel is up'));
    expect(n.up().text.toLowerCase(), isNot(contains('traffic is going')));
  });
}
