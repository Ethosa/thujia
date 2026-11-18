import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/widgets/log_view.dart';

void main() {
  test('parses stamped Thujia lines', () {
    final line = parseLogLine(
      '10:39:34.788 I/state tech log=info trafficTrace=false',
    );
    expect(line.time, '10:39:34.788');
    expect(line.level, 'I');
    expect(line.tag, 'state');
    expect(line.message, 'tech log=info trafficTrace=false');
    expect(line.isError, isFalse);
  });

  test('parses errors and warnings', () {
    expect(parseLogLine('10:40:01.001 E/tun missing wintun.dll').isError, isTrue);
    expect(parseLogLine('10:40:01.002 W/vpn handshake slow').isWarn, isTrue);
    expect(parseLogLine('ERROR failed to start xray').isError, isTrue);
    expect(parseLogLine('[WARN] retry').isWarn, isTrue);
  });
}
