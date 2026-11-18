import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/features/vpn/olcrtc_config.dart';
import 'package:vpn_mastery/models/profile.dart';

void main() {
  test('toCliYaml writes official olcrtc client YAML', () {
    final json = OlcrtcConfigBuilder.build(
      Profile(
        id: '1',
        name: 'olc',
        protocol: ProxyProtocol.olcrtc,
        server: 'meet.example.org',
        serverPort: 443,
        outbound: {
          'provider': 'jitsi',
          'transport': 'vp8channel',
          'room': 'https://meet.example.org/room',
          'key': List.filled(64, 'a').join(),
        },
      ),
    );
    final yaml = OlcrtcConfigBuilder.toCliYaml(json);
    expect(yaml, contains('mode: cnc'));
    expect(yaml, contains('provider: "jitsi"'));
    expect(yaml, contains('transport: "vp8channel"'));
    expect(yaml, contains('port: 10809'));
    expect(yaml, contains('vp8:'));
    expect(yaml, isNot(contains('Closure')));
  });
}
