import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/platform/vpn_types.dart';
import 'package:vpn_mastery/utils/traffic_format.dart';
import 'package:vpn_mastery/utils/tun_traffic_parse.dart';

void main() {
  test('TrafficSnapshot defaults to zero', () {
    const snap = TrafficSnapshot();
    expect(snap.rxBytes, 0);
    expect(snap.txBytes, 0);
  });

  test('bytes uses compact SI units', () {
    expect(TrafficFormat.bytes(0), '0B');
    expect(TrafficFormat.bytes(512), '512B');
    expect(TrafficFormat.bytes(5000), '5.0KB');
    expect(TrafficFormat.bytes(15000), '15KB');
    expect(TrafficFormat.bytes(1500000), '1.5MB');
  });

  test('line shows rates and omits empty session total', () {
    expect(
      TrafficFormat.line(rxBps: 0, txBps: 0, rxTotal: 0, txTotal: 0),
      '↓0B/s  ↑0B/s',
    );
    expect(
      TrafficFormat.line(rxBps: 2000, txBps: 1000, rxTotal: 8000, txTotal: 2000),
      '↓2.0KB/s  ↑1.0KB/s  ·  10KB',
    );
    expect(TrafficFormat.sessionTotal(rxTotal: 0, txTotal: 0), isNull);
    expect(
      TrafficFormat.sessionTotal(rxTotal: 8000, txTotal: 2000),
      '10KB',
    );
  });

  test('proc net and netsh pick TUN not Ethernet', () {
    final proc = TunTrafficParse.fromProcNetDev('''
Inter-|   Receive                                                |  Transmit
 face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed
  eth0: 999 0 0 0 0 0 0 0 888 0 0 0 0 0 0 0
  tun0: 123 0 0 0 0 0 0 0 456 0 0 0 0 0 0 0
''');
    expect(proc.rxBytes, 123);
    expect(proc.txBytes, 456);

    final netsh = TunTrafficParse.fromNetshSubinterfaces('''
       MTU  MediaSense     Bytes In  Bytes Out  Interface
---------  ----------  -----------  ---------  -------------
     1500           1      9999999    8888888  Ethernet
     1420           1         1111       2222  sing-box
''');
    expect(netsh.rxBytes, 1111);
    expect(netsh.txBytes, 2222);
    expect(TunTrafficParse.isTunName('tun0'), isTrue);
    expect(TunTrafficParse.isTunName('vpn0'), isTrue);
    expect(TunTrafficParse.isTunName('Ethernet'), isFalse);
  });
}
