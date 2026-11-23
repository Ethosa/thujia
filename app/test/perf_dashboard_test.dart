import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/features/dashboard/dashboard_page.dart';
import 'package:vpn_mastery/features/dashboard/traffic_chart.dart';
import 'package:vpn_mastery/models/session_record.dart';
import 'package:vpn_mastery/models/traffic_tick.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/platform/windows_tun_traffic.dart';
import 'package:vpn_mastery/utils/diag_log_tail.dart';
import 'package:vpn_mastery/utils/ping_histogram.dart';
import 'package:vpn_mastery/utils/traffic_format.dart';
import 'package:vpn_mastery/utils/tun_traffic_parse.dart';

void main() {
  test('appendTrafficSample caps the ring', () {
    var samples = <TrafficSample>[];
    for (var i = 0; i < 650; i++) {
      samples = appendTrafficSample(
        samples,
        TrafficSample(atMs: i, rxBps: i, txBps: 0),
        cap: 600,
      );
    }
    expect(samples.length, 600);
    expect(samples.first.atMs, 50);
    expect(samples.last.atMs, 649);
  });

  test('session history encode round-trip and cap', () {
    final rec = SessionRecord(
      id: 'a',
      startMs: 1000,
      endMs: 4000,
      nodeName: 'Helsinki',
      protocol: 'VLESS',
      countryCode: 'FI',
      rxBytes: 10,
      txBytes: 20,
      pingMs: 42,
    );
    final json = encodeSessionHistoryJson([rec]);
    final back = decodeSessionHistoryJson(json);
    expect(back, hasLength(1));
    expect(back.first.nodeName, 'Helsinki');
    expect(back.first.duration, const Duration(milliseconds: 3000));
    expect(back.first.totalBytes, 30);

    var list = <SessionRecord>[];
    for (var i = 0; i < 55; i++) {
      list = pushSessionRecord(
        list,
        SessionRecord(
          id: '$i',
          startMs: i,
          endMs: i + 1,
          nodeName: 'n$i',
          protocol: 'VLESS',
        ),
        cap: 50,
      );
    }
    expect(list, hasLength(50));
    expect(list.first.id, '54');
  });

  test('ping histogram buckets', () {
    final h = PingHistogram.fromPings([12, 80, 150, 250, null, 400]);
    expect(h.total, 6);
    expect(h.counts[PingBin.lt100.index], 2);
    expect(h.counts[PingBin.lt300.index], 2);
    expect(h.counts[PingBin.slow.index], 1);
    expect(h.counts[PingBin.none.index], 1);
    expect(PingHistogram.fromPings(const [3718]).counts[PingBin.slow.index], 1);
    expect(PingHistogram.fromPings(const []).isEmpty, isTrue);
  });

  test('log tail keeps last lines', () {
    expect(joinLogTail(['a', 'b', 'c', 'd'], maxLines: 2), 'c\nd');
    expect(tailLogText('a\nb\nc', maxLines: 2), 'b\nc');
    expect(joinLogTail(const [], maxLines: 10), '');
  });

  test('lerpBpsSeries morphs and resamples', () {
    expect(lerpBpsSeries(const [], const [10, 20], 0), [0.0, 0.0]);
    expect(lerpBpsSeries(const [], const [10, 20], 1), [10.0, 20.0]);
    expect(lerpBpsSeries(const [0, 0], const [10, 20], 0.5), [5.0, 10.0]);
    expect(resampleSeries(const [0, 10], 3), [0.0, 5.0, 10.0]);
  });

  testWidgets('dashboard shows hero and idle traffic', (tester) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final state = AppState();
    await tester.pumpWidget(
      MaterialApp(
        home: AppStateScope(notifier: state, child: const DashboardPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Дашборд'), findsWidgets);
    // The hero renders its labels as uppercase IDE-style captions.
    expect(find.text('VPN ВЫКЛЮЧЕН'), findsOneWidget);
    expect(find.text('ПИНГ УЗЛА'), findsOneWidget);
    expect(find.text('ЗАГРУЗКА'), findsOneWidget);
    expect(find.text('ОТДАЧА'), findsOneWidget);
    expect(
      find.text(
        'Сейчас нет измерений. Нажмите «Пинг» или подождите автопроверку.',
      ),
      findsOneWidget,
    );
    expect(find.text('График появится, когда пойдёт трафик'), findsOneWidget);
    expect(find.text('Запись появится, когда отключите VPN'), findsOneWidget);
  });

  test('clock format', () {
    expect(TrafficFormat.clock(const Duration(seconds: 5)), '00:05');
    expect(
      TrafficFormat.clock(const Duration(minutes: 2, seconds: 3)),
      '02:03',
    );
    expect(
      TrafficFormat.clock(const Duration(hours: 1, minutes: 2, seconds: 3)),
      '1:02:03',
    );
  });

  test('MIB_IF_TABLE2 bytes pick tun alias', () {
    final bytes = Uint8List(kMibIfTable2Header + kMibIfRow2Size);
    final data = ByteData.sublistView(bytes);
    data.setUint32(0, 1, Endian.host);
    const alias = 'sing-box';
    for (var i = 0; i < alias.length; i++) {
      data.setUint16(
        kMibIfTable2Header + kMibIfRow2Alias + i * 2,
        alias.codeUnitAt(i),
        Endian.host,
      );
    }
    data.setUint32(kMibIfTable2Header + kMibIfRow2Index, 17, Endian.host);
    data.setUint64(kMibIfTable2Header + kMibIfRow2InOctets, 1111, Endian.host);
    data.setUint64(kMibIfTable2Header + kMibIfRow2OutOctets, 2222, Endian.host);
    final parsed = parseMibIfTable2Bytes(bytes);
    expect(parsed.index, 17);
    expect(parsed.snapshot.rxBytes, 1111);
    expect(parsed.snapshot.txBytes, 2222);
    expect(TunTrafficParse.tunMtuHint(1420), isTrue);
    expect(TunTrafficParse.tunMtuHint(1500), isFalse);
  });
}
