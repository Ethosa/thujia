import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/services/through_http_probe.dart';

void main() {
  test('parses exit IP and country from Cloudflare trace', () {
    const body = 'fl=123abc\n'
        'h=cloudflare.com\n'
        'ip=185.40.7.97\n'
        'ts=1796187522.1\n'
        'loc=NL\n'
        'tls=TLSv1.3\n';
    final info = parseExitTrace(body);
    expect(info, isNotNull);
    expect(info!.ip, '185.40.7.97');
    expect(info.countryCode, 'NL');
  });

  test('rejects a trace without a valid IP', () {
    expect(parseExitTrace('loc=NL\n'), isNull);
    expect(parseExitTrace('ip=\nloc=NL\n'), isNull);
    expect(parseExitTrace('ip=has space\nloc=NL\n'), isNull);
  });

  test('keeps the IP when the country is malformed', () {
    final info = parseExitTrace('ip=1.2.3.4\nloc=usa\n');
    expect(info, isNotNull);
    expect(info!.ip, '1.2.3.4');
    expect(info.countryCode, isNull);
  });
}
