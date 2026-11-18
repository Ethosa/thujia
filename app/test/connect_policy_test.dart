import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/services/connect_policy.dart';

void main() {
  group('shouldAutoConnectOnLaunch', () {
    test('never / always', () {
      expect(
        shouldAutoConnectOnLaunch(
          policy: LaunchConnectPolicy.never,
          smartConnect: true,
          vpnDisconnected: true,
          onWifi: false,
          wifiSsid: null,
          homeSsids: const [],
        ),
        isFalse,
      );
      expect(
        shouldAutoConnectOnLaunch(
          policy: LaunchConnectPolicy.always,
          smartConnect: true,
          vpnDisconnected: true,
          onWifi: true,
          wifiSsid: 'Home',
          homeSsids: const ['Home'],
        ),
        isTrue,
      );
      expect(
        shouldAutoConnectOnLaunch(
          policy: LaunchConnectPolicy.always,
          smartConnect: false,
          vpnDisconnected: true,
          onWifi: false,
          wifiSsid: null,
          homeSsids: const [],
        ),
        isFalse,
      );
    });

    test('away from home skips marked SSID', () {
      expect(
        shouldAutoConnectOnLaunch(
          policy: LaunchConnectPolicy.awayFromHome,
          smartConnect: true,
          vpnDisconnected: true,
          onWifi: true,
          wifiSsid: '"HomeWiFi"',
          homeSsids: const ['homewifi'],
        ),
        isFalse,
      );
      expect(
        shouldAutoConnectOnLaunch(
          policy: LaunchConnectPolicy.awayFromHome,
          smartConnect: true,
          vpnDisconnected: true,
          onWifi: true,
          wifiSsid: 'Cafe',
          homeSsids: const ['homewifi'],
        ),
        isTrue,
      );
      expect(
        shouldAutoConnectOnLaunch(
          policy: LaunchConnectPolicy.awayFromHome,
          smartConnect: true,
          vpnDisconnected: true,
          onWifi: false,
          wifiSsid: null,
          homeSsids: const ['homewifi'],
        ),
        isTrue,
      );
      expect(
        shouldAutoConnectOnLaunch(
          policy: LaunchConnectPolicy.awayFromHome,
          smartConnect: true,
          vpnDisconnected: true,
          onWifi: true,
          wifiSsid: null,
          homeSsids: const ['homewifi'],
        ),
        isFalse,
      );
      expect(
        shouldAutoConnectOnLaunch(
          policy: LaunchConnectPolicy.awayFromHome,
          smartConnect: true,
          vpnDisconnected: true,
          onWifi: true,
          wifiSsid: 'Cafe',
          homeSsids: const [],
        ),
        isTrue,
      );
    });

    test('migrates legacy on-launch bool', () {
      expect(
        LaunchConnectPolicyX.fromPrefs(null, legacyOnLaunch: true),
        LaunchConnectPolicy.always,
      );
      expect(
        LaunchConnectPolicyX.fromPrefs(null, legacyOnLaunch: false),
        LaunchConnectPolicy.never,
      );
      expect(
        LaunchConnectPolicyX.fromPrefs('awayFromHome', legacyOnLaunch: true),
        LaunchConnectPolicy.awayFromHome,
      );
    });
  });
}
