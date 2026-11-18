import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/utils/country_code.dart';

Profile _node(String name, {String server = 'example.com'}) => Profile(
      id: name,
      name: name,
      protocol: ProxyProtocol.vless,
      server: server,
      serverPort: 443,
      outbound: const {'type': 'vless'},
    );

void main() {
  test('reads any regional-indicator flag, not only the name map', () {
    expect(CountryCode.fromName('🇱🇺 VLESS | TCP'), 'LU');
    expect(CountryCode.fromName('🇳🇱 VMESS | gRPC'), 'NL');
    expect(CountryCode.fromName('🇺🇦 Ukraine node'), 'UA');
  });

  test('strips a leading ISO prefix from the display title', () {
    expect(CountryCode.displayTitle('NL TROJAN | TCP'), 'TROJAN | TCP');
  });

  test('nodes without a country in the remark have no country code', () {
    expect(CountryCode.fromName('g2um6cnsuy'), isNull);
    expect(CountryCode.fromName('MTProto'), isNull);
    expect(_node('g2um6cnsuy').countryCode, isNull);
  });

  test('ukraine is UA, not GB from substring uk', () {
    expect(CountryCode.fromName('Ukraine'), 'UA');
    expect(CountryCode.fromName('ukraine-vless'), 'UA');
    expect(CountryCode.fromName('UK London'), 'GB');
    expect(CountryCode.fromName('uk'), 'GB');
  });

  test('does not invent countries from false ISO heuristics', () {
    expect(CountryCode.fromName('BESTUS01'), isNull);
    expect(CountryCode.fromName('Singapore IN'), 'SG');
    expect(CountryCode.fromName('Singapore IN'), isNot('IN'));
  });

  test('accepts explicit leading ISO and glued panel titles', () {
    expect(CountryCode.fromName('NL Naive'), 'NL');
    expect(CountryCode.fromName('NLNaive'), 'NL');
    expect(CountryCode.fromName('FI-VLESS-1'), 'FI');
    expect(CountryCode.fromName('US01'), 'US');
    expect(CountryCode.fromName('[DE] Frankfurt'), 'DE');
  });
}
