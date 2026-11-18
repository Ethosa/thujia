import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/services/reconnect_policy.dart';

void main() {
  test('fatal engine errors do not auto-reconnect', () {
    expect(isRecoverableTunnelError('missing config'), isFalse);
    expect(isRecoverableTunnelError('VPN not prepared'), isFalse);
    expect(isRecoverableTunnelError('core xray not bundled'), isFalse);
    expect(isRecoverableTunnelError('permission denied'), isFalse);
    expect(
      isRecoverableTunnelError(
        'libopenflux.so missing in /data/app/lib/arm64',
      ),
      isFalse,
    );
  });

  test('runtime tunnel failures are recoverable', () {
    expect(isRecoverableTunnelError('recovery timeout'), isTrue);
    expect(isRecoverableTunnelError('proxy connection refused'), isTrue);
    expect(isRecoverableTunnelError('TUN not established'), isTrue);
    expect(isRecoverableTunnelError(''), isTrue);
  });

  test('backoff grows then caps at 32s', () {
    expect(reconnectBackoff(0), const Duration(seconds: 1));
    expect(reconnectBackoff(1), const Duration(seconds: 8));
    expect(reconnectBackoff(2), const Duration(seconds: 16));
    expect(reconnectBackoff(3), const Duration(seconds: 32));
    expect(reconnectBackoff(9), const Duration(seconds: 32));
  });
}
