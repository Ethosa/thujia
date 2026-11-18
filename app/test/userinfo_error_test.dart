import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/features/subscription/subscription_userinfo.dart';
import 'package:vpn_mastery/l10n/app_strings.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/models/subscription.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/widgets/ui_feedback.dart';

void main() {
  test('parses subscription-userinfo header', () {
    final info = SubscriptionUserinfo.parse(
      'upload=100; download=200; total=1000; expire=1893456000',
    );
    expect(info, isNotNull);
    expect(info!.upload, 100);
    expect(info.download, 200);
    expect(info.total, 1000);
    expect(info.used, 300);
    expect(info.hasQuota, isTrue);
    expect(info.expire, isNotNull);
  });

  test('round-trips userinfo through Subscription JSON', () {
    final info = SubscriptionUserinfo.parse(
      'upload=1; download=2; total=10; expire=1893456000',
    );
    final sub = Subscription(
      id: 's',
      name: 'Mine',
      url: 'https://example.com/sub',
      profiles: [
        Profile(
          id: 'p',
          name: 'NL',
          protocol: ProxyProtocol.vless,
          server: 'nl.example.com',
          serverPort: 443,
          outbound: const {'type': 'vless'},
        ),
      ],
      userinfo: info,
    );
    final copy = Subscription.fromJson(sub.toJson());
    expect(copy.userinfo?.upload, 1);
    expect(copy.userinfo?.download, 2);
    expect(copy.userinfo?.total, 10);
    expect(copy.userinfo?.expire, info!.expire);
  });

  test('maps qWDTT and AWG engine errors', () {
    final t = AppStrings(AppLocale.en);
    expect(mapEngineError('sidecarMissing:qwdtt', t), t.desktopSidecarMissing);
    expect(
      mapEngineError('qwdtt SOCKS port 10814 is already in use', t),
      t.desktopSocksPortBusy,
    );
    expect(mapEngineError('qwdtt exited immediately', t), t.qwdttConnectFailed);
    expect(mapEngineError('csqtt exited immediately', t), t.csqttConnectFailed);
    expect(mapEngineError('no amneziawg-go sidecar', t), t.awgNeedsSidecar);
    expect(mapEngineError('mieru crashed', t), t.mieruConnectFailed);
    expect(mapEngineError('olcrtc room missing', t), t.olcrtcConnectFailed);
    expect(mapEngineError('missing credentials', t), t.incompleteCredentials);
    expect(
      mapEngineError('sing-box exited immediately', t),
      t.engineStartFailed,
    );
  });

  test('experimental protocols stay in the list', () async {
    final state = AppState();
    state.subscriptions = [
      Subscription(
        id: 's',
        name: 'Mine',
        url: 'https://example.com/sub',
        profiles: [
          Profile(
            id: 'vless',
            name: 'NL',
            protocol: ProxyProtocol.vless,
            server: 'nl.example.com',
            serverPort: 443,
            outbound: const {'type': 'vless'},
          ),
          Profile(
            id: 'qwdtt',
            name: 'TT',
            protocol: ProxyProtocol.qwdtt,
            server: 'tt.example.com',
            serverPort: 443,
            outbound: const {'type': 'qwdtt'},
          ),
        ],
      ),
    ];
    state.activeSubscriptionId = 's';
    expect(state.visibleProfiles.map((p) => p.id).toSet(), {'vless', 'qwdtt'});
  });
}
