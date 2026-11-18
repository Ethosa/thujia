import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/features/vpn/connect_health.dart';

void main() {
  test('dns exchanged for an app host is healthy', () {
    const logs = '''
I/libbox[main]: dns: exchanged www.google.com NOERROR
''';
    expect(
      ConnectHealth.hasHealthyTraffic(logs, proxyHost: 'node.example.com'),
      isTrue,
    );
  });

  test('dns exchanged only for the proxy host is not healthy', () {
    const logs = '''
I/libbox[main]: dns: exchanged node.example.com NOERROR
''';
    expect(
      ConnectHealth.hasHealthyTraffic(logs, proxyHost: 'node.example.com'),
      isFalse,
    );
  });

  test('proxy outbound to a non-node host is healthy', () {
    const logs = '''
I/libbox[main]: outbound/vless[proxy]: outbound connection to 142.250.1.1:443
''';
    expect(
      ConnectHealth.hasHealthyTraffic(logs, proxyHost: 'node.example.com'),
      isTrue,
    );
  });

  test('xray access accepted tcp to DNS is healthy', () {
    const logs = '''
I/xray-access[xray]: 127.0.0.1:51234 accepted tcp:1.1.1.1:53
''';
    expect(
      ConnectHealth.hasHealthyTraffic(logs, proxyHost: 'node.example.com'),
      isTrue,
    );
  });

  test('marker ignores older session traffic', () {
    const logs = '''
I/libbox[main]: dns: exchanged www.google.com NOERROR
I/connect[main]: traffic-proof 99 singbox
I/libbox[main]: outbound/vless[proxy]: outbound connection to node.example.com:443
''';
    expect(
      ConnectHealth.hasHealthyTrafficAfterMarker(
        logs,
        marker: 'traffic-proof 99 singbox',
        proxyHost: 'node.example.com',
      ),
      isFalse,
    );
  });
}
