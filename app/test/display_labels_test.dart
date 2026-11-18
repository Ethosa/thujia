import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/l10n/app_strings.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/utils/display_labels.dart';

Profile _node(
  String name,
  ProxyProtocol protocol, {
  Map<String, dynamic>? outbound,
}) =>
    Profile(
      id: name,
      name: name,
      protocol: protocol,
      server: 'example.com',
      serverPort: 443,
      outbound: outbound ??
          {
            'type': protocol.name,
            'server': 'example.com',
            'server_port': 443,
          },
    );

void main() {
  final ru = AppStrings(AppLocale.ru);

  test('host-like subscription names become a friendly label', () {
    expect(
      DisplayLabels.subscription('utcfetcherdotnet.truemargin.com', ru),
      ru.mySubscription,
    );
    expect(
      DisplayLabels.subscription('https://example.com/sub', ru),
      ru.mySubscription,
    );
    expect(DisplayLabels.subscription('Домашняя', ru), 'Домашняя');
  });

  test('keeps protocol titles like VLESS | TCP', () {
    final p = _node('NL VLESS | TCP-g2um6cnsuy', ProxyProtocol.vless);
    expect(
      DisplayLabels.node(p),
      'VLESS | TCP-g2um6cnsuy',
    );
    expect(DisplayLabels.transport(p), isNull);
  });

  test('keeps gRPC in the title and exposes transport', () {
    final p = _node(
      'NL VLESS | gRPC',
      ProxyProtocol.vless,
      outbound: {
        'transport': {'type': 'grpc'},
      },
    );
    expect(DisplayLabels.node(p), 'VLESS | gRPC');
    expect(DisplayLabels.transport(p), 'gRPC');
    expect(DisplayLabels.transportBadge(p), 'gRPC');
  });

  test('readable OLCRTC remarks stay readable', () {
    final p = _node('OLCRTC wbstream stream.wb.ru', ProxyProtocol.olcrtc);
    expect(
      DisplayLabels.node(p),
      'OLCRTC wbstream stream.wb.ru',
    );
  });

  test('strips leading country code but keeps the remark', () {
    final p = _node(
      'GB VPN aaakn3ic7fzlbxq5ep4rlv-zh',
      ProxyProtocol.vless,
    );
    expect(
      DisplayLabels.node(p),
      'VPN aaakn3ic7fzlbxq5ep4rlv-zh',
    );
  });

  test('keeps raw node ids instead of a placeholder', () {
    final p = _node('g2um6cnsuy', ProxyProtocol.awg);
    expect(DisplayLabels.node(p, unnamed: 'Сервер'), 'g2um6cnsuy');
  });

  test('table transport maps tcp to raw and keeps xhttp/grpc', () {
    final tcp = _node('a', ProxyProtocol.vless);
    expect(DisplayLabels.tableTransport(tcp), 'raw');
    expect(DisplayLabels.tableTls(tcp), isNull);

    final grpc = _node(
      'b',
      ProxyProtocol.vless,
      outbound: {
        'transport': {'type': 'grpc'},
        'tls': {'enabled': true},
      },
    );
    expect(DisplayLabels.tableTransport(grpc), 'grpc');
    expect(DisplayLabels.tableTls(grpc), 'TLS');

    final xhttp = _node(
      'c',
      ProxyProtocol.vless,
      outbound: {
        'transport': {'type': 'xhttp'},
        'tls': {
          'enabled': true,
          'reality': {'enabled': true},
        },
      },
    );
    expect(DisplayLabels.tableTransport(xhttp), 'xhttp');
    expect(DisplayLabels.tableTls(xhttp), 'reality');
  });

  test('diagnostics folder action is labeled for desktop', () {
    expect(ru.diagOpenFolder, 'Открыть папку с логами');
    expect(AppStrings(AppLocale.en).diagOpenFolder, 'Open logs folder');
  });
}
