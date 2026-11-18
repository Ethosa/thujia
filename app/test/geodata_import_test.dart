import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/services/geodata_catalog.dart';

void main() {
  test('resolveTarget maps filenames', () {
    expect(
      GeodataCatalog.resolveTarget('geoip.dat', len: 1_000_000).fileName,
      'geoip.dat',
    );
    expect(
      GeodataCatalog.resolveTarget(
        'https://x/release/geosite.dat',
        len: 50_000_000,
      ).fileName,
      'geosite.dat',
    );
    expect(
      GeodataCatalog.resolveTarget(
        'geosite-ru-available-only-inside.srs',
        len: 2000,
      ).fileName,
      'geosite-ru-available-only-inside.srs',
    );
  });

  test('resolveTarget guesses large files as geosite', () {
    expect(
      GeodataCatalog.resolveTarget('unknown.bin', len: 40 * 1024 * 1024).fileName,
      'geosite.dat',
    );
    expect(
      GeodataCatalog.resolveTarget('unknown.bin', len: 2 * 1024 * 1024).fileName,
      'geoip.dat',
    );
  });

  test('import rejects non-HTTPS URLs', () async {
    GeodataCatalog.resetForTest();
    expect(
      () => GeodataCatalog.importFromUrl('http://example.com/geoip.dat'),
      throwsA(isA<GeodataImportException>()),
    );
  });

  test('importBytes writes to temp dir', () async {
    GeodataCatalog.resetForTest();
    final dir = Directory.systemTemp.createTempSync('thujia_geodata_test');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      GeodataCatalog.resetForTest();
    });
    await GeodataCatalog.ensureInstalled(baseDir: dir.path, force: true);
    final payload = List<int>.filled(5000, 0xAB);
    final kind = await GeodataCatalog.importBytes('geoip.dat', payload);
    expect(kind, GeodataTarget.geoip);
    expect(GeodataCatalog.hasFile('geoip.dat'), isTrue);
    expect(GeodataCatalog.datDir, isNotNull);
  });

  test('isReady requires real geoip+geosite or RU srs, not any file', () {
    const empty = GeodataInstallInfo(dir: '/tmp', files: []);
    expect(empty.isReady, isFalse);
    const junk = GeodataInstallInfo(
      dir: '/tmp',
      files: [GeodataFileInfo(name: 'readme.txt', bytes: 12)],
    );
    expect(junk.isReady, isFalse);
    expect(junk.readyFor(coreId: 'xray'), isFalse);
    const xray = GeodataInstallInfo(
      dir: '/tmp',
      files: [
        GeodataFileInfo(name: 'geoip.dat', bytes: 1000),
        GeodataFileInfo(name: 'geosite.dat', bytes: 2000),
      ],
    );
    expect(xray.isReady, isTrue);
    expect(xray.readyFor(coreId: 'xray'), isTrue);
    const srs = GeodataInstallInfo(
      dir: '/tmp',
      files: [GeodataFileInfo(name: 'geoip-ru.srs', bytes: 500)],
    );
    expect(srs.readyFor(coreId: 'singbox', geoId: 'russia'), isTrue);
    expect(srs.readyFor(coreId: 'xray'), isFalse);
  });

  test('catalog xrayDatReady is independent of srsReady', () {
    GeodataCatalog.resetForTest(
      dir: '/tmp',
      xrayDatReady: false,
      srsReady: true,
    );
    expect(GeodataCatalog.isAvailable, isTrue);
    expect(GeodataCatalog.xrayDatReady, isFalse);
    expect(GeodataCatalog.srsReady, isTrue);
    GeodataCatalog.resetForTest(dir: '/tmp', ready: true);
    expect(GeodataCatalog.xrayDatReady, isTrue);
    expect(GeodataCatalog.srsReady, isTrue);
    GeodataCatalog.resetForTest();
  });

  test('APK asset list excludes bulky Xray dats', () {
    expect(GeodataCatalog.assetFiles, isNot(contains('geoip.dat')));
    expect(GeodataCatalog.assetFiles, isNot(contains('geosite.dat')));
    expect(GeodataCatalog.assetFiles, contains('geoip-ru.srs'));
    expect(GeodataCatalog.assetFiles, contains('geosite-ru-available-only-inside.srs'));
    expect(GeodataCatalog.xrayDatFiles, equals(['geoip.dat', 'geosite.dat']));
  });

  test('ensureInstalled copies sidecar Xray dats', () async {
    GeodataCatalog.resetForTest();
    final root = Directory.systemTemp.createTempSync('thujia_geo_root');
    final sidecar = Directory.systemTemp.createTempSync('thujia_geo_side');
    addTearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
      if (sidecar.existsSync()) sidecar.deleteSync(recursive: true);
      GeodataCatalog.resetForTest();
    });
    File('${sidecar.path}${Platform.pathSeparator}geoip.dat')
        .writeAsBytesSync(List<int>.filled(5000, 0x11));
    File('${sidecar.path}${Platform.pathSeparator}geosite.dat')
        .writeAsBytesSync(List<int>.filled(6000, 0x22));
    GeodataCatalog.sidecarDirsOverride = [sidecar.path];
    await GeodataCatalog.ensureInstalled(baseDir: root.path, force: true);
    expect(GeodataCatalog.hasFile('geoip.dat'), isTrue);
    expect(GeodataCatalog.hasFile('geosite.dat'), isTrue);
    expect(GeodataCatalog.xrayDatReady, isTrue);
  });
}
