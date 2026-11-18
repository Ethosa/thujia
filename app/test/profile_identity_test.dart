import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/models/profile.dart';

Profile _node({
  required String id,
  required String name,
  String server = 'nl.example.com',
  int port = 443,
  String uuid = '11111111-1111-1111-1111-111111111111',
  String? rawUri,
}) {
  return Profile(
    id: id,
    name: name,
    protocol: ProxyProtocol.vless,
    server: server,
    serverPort: port,
    outbound: {
      'type': 'vless',
      'server': server,
      'server_port': port,
      'uuid': uuid,
    },
    rawUri: rawUri,
  );
}

void main() {
  test('retainProfileIds keeps UUID when share link matches', () {
    const link = 'vless://11111111-1111-1111-1111-111111111111@nl.example.com:443';
    final previous = [_node(id: 'keep-me', name: 'NL', rawUri: link)];
    final incoming = [_node(id: 'fresh-uuid', name: 'NL', rawUri: link)];
    final merged = retainProfileIds(previous, incoming);
    expect(merged, hasLength(1));
    expect(merged.first.id, 'keep-me');
    expect(merged.first.rawUri, link);
  });

  test('retainProfileIds keeps UUID when clash node has no rawUri', () {
    final previous = [_node(id: 'stable', name: 'NL Gcore')];
    final incoming = [_node(id: 'new', name: 'NL Gcore')];
    expect(retainProfileIds(previous, incoming).single.id, 'stable');
  });

  test('retainProfileIds ignores remark changes in the share link', () {
    const oldLink =
        'vless://11111111-1111-1111-1111-111111111111@nl.example.com:443#old';
    const newLink =
        'vless://11111111-1111-1111-1111-111111111111@nl.example.com:443#new-name';
    final previous = [_node(id: 'keep-me', name: 'old', rawUri: oldLink)];
    final incoming = [_node(id: 'fresh', name: 'new-name', rawUri: newLink)];
    expect(retainProfileIds(previous, incoming).single.id, 'keep-me');
  });

  test('retainProfileIds keeps id when only the display name changes', () {
    final previous = [_node(id: 'stable', name: 'NL 1')];
    final incoming = [_node(id: 'new', name: 'NL renamed')];
    expect(retainProfileIds(previous, incoming).single.id, 'stable');
  });

  test('retainProfileIds treats different uuid as a new node', () {
    final previous = [_node(id: 'old', name: 'NL', uuid: 'aaa')];
    final incoming = [_node(id: 'new', name: 'NL', uuid: 'bbb')];
    expect(retainProfileIds(previous, incoming).single.id, 'new');
  });

  test('retainProfileIds matches duplicates in order', () {
    const link = 'vless://u@nl.example.com:443';
    final previous = [
      _node(id: 'a', name: 'one', rawUri: link),
      _node(id: 'b', name: 'two', rawUri: link),
    ];
    final incoming = [
      _node(id: 'n1', name: 'one', rawUri: link),
      _node(id: 'n2', name: 'two', rawUri: link),
    ];
    final merged = retainProfileIds(previous, incoming);
    expect(merged.map((p) => p.id), ['a', 'b']);
  });

  test('retainProfileIds assigns a new id to a newly added node', () {
    final previous = [_node(id: 'old', name: 'NL')];
    final incoming = [
      _node(id: 'old-refresh', name: 'NL'),
      _node(id: 'brand-new', name: 'DE', server: 'de.example.com'),
    ];
    final merged = retainProfileIds(previous, incoming);
    expect(merged.map((p) => p.id), ['old', 'brand-new']);
  });
}
