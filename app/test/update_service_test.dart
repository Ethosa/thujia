import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vpn_mastery/services/update_service.dart';

GithubAsset _asset(String name, {int size = 1024}) => GithubAsset(
  name: name,
  url: 'https://example.invalid/$name',
  size: size,
);

GithubRelease _release({String tag = 'v2.0.52', List<GithubAsset>? assets}) {
  return GithubRelease(
    tagName: tag,
    name: 'Thujia $tag',
    body: '### Changes\n\n- One fix\n- One feature',
    htmlUrl: 'https://example.invalid/releases/$tag',
    publishedAt: DateTime.utc(2026, 12, 3),
    assets:
        assets ??
        [
          _asset('thujia-2.0.52-arm64-v8a.apk', size: 117000000),
          _asset('thujia-2.0.52-armeabi-v7a.apk', size: 113000000),
          _asset('thujia-2.0.52-universal.apk', size: 314000000),
          _asset('thujia-2.0.52-windows-x64-setup.exe', size: 107000000),
          _asset('thujia-2.0.52-linux-amd64.AppImage', size: 135000000),
          _asset('SHA256SUMS.txt', size: 500),
        ],
  );
}

void main() {
  test('version comparison handles v prefix and numeric segments', () {
    expect(compareVersions('2.0.52', '2.0.51'), greaterThan(0));
    expect(compareVersions('v2.0.51', '2.0.51'), 0);
    expect(compareVersions('2.1', '2.0.99'), greaterThan(0));
    expect(compareVersions('2.0.51+251', '2.0.51'), 0);
    expect(compareVersions('2.0.51-beta', '2.0.51'), lessThan(0));
  });

  test('asset picker follows the platform and falls back to universal', () {
    final release = _release();
    expect(
      pickAsset(release, UpdatePlatform.androidArm64)!.name,
      'thujia-2.0.52-arm64-v8a.apk',
    );
    expect(
      pickAsset(release, UpdatePlatform.androidArm)!.name,
      'thujia-2.0.52-armeabi-v7a.apk',
    );
    expect(
      pickAsset(release, UpdatePlatform.windows)!.name,
      'thujia-2.0.52-windows-x64-setup.exe',
    );
    expect(
      pickAsset(release, UpdatePlatform.linux)!.name,
      'thujia-2.0.52-linux-amd64.AppImage',
    );

    final splitOnly = _release(
      assets: [
        _asset('thujia-2.0.52-arm64-v8a.apk'),
        _asset('thujia-2.0.52-universal.apk'),
      ],
    );
    expect(
      pickAsset(splitOnly, UpdatePlatform.androidArm)!.name,
      'thujia-2.0.52-universal.apk',
    );
  });

  test('check parses the latest stable release and detects an update', () async {
    final json = {
      'tag_name': 'v2.0.52',
      'name': 'Thujia 2.0.52',
      'body': '### Changes\n\n- OTA updates',
      'html_url': 'https://github.com/Ethosa/thujia/releases/tag/v2.0.52',
      'published_at': '2026-12-03T00:00:00Z',
      'assets': [
        {
          'name': 'thujia-2.0.52-arm64-v8a.apk',
          'browser_download_url':
              'https://github.com/Ethosa/thujia/releases/download/v2.0.52/thujia-2.0.52-arm64-v8a.apk',
          'size': 117000000,
        },
        {
          'name': 'thujia-2.0.52-armeabi-v7a.apk',
          'browser_download_url':
              'https://github.com/Ethosa/thujia/releases/download/v2.0.52/thujia-2.0.52-armeabi-v7a.apk',
          'size': 113000000,
        },
        {
          'name': 'thujia-2.0.52-universal.apk',
          'browser_download_url':
              'https://github.com/Ethosa/thujia/releases/download/v2.0.52/thujia-2.0.52-universal.apk',
          'size': 314000000,
        },
        {
          'name': 'thujia-2.0.52-windows-x64-setup.exe',
          'browser_download_url':
              'https://github.com/Ethosa/thujia/releases/download/v2.0.52/thujia-2.0.52-windows-x64-setup.exe',
          'size': 107000000,
        },
        {
          'name': 'thujia-2.0.52-linux-amd64.AppImage',
          'browser_download_url':
              'https://github.com/Ethosa/thujia/releases/download/v2.0.52/thujia-2.0.52-linux-amd64.AppImage',
          'size': 135000000,
        },
        {
          'name': 'SHA256SUMS.txt',
          'browser_download_url':
              'https://github.com/Ethosa/thujia/releases/download/v2.0.52/SHA256SUMS.txt',
          'size': 500,
        },
      ],
    };
    final client = MockClient((request) async {
      expect(request.url.path, '/repos/Ethosa/thujia/releases/latest');
      return http.Response.bytes(
        utf8.encode(jsonEncode(json)),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final service = UpdateService(client: client);
    addTearDown(service.dispose);

    final check = await service.check(currentVersion: '2.0.51');
    expect(check.latestVersion, '2.0.52');
    expect(check.hasUpdate, isTrue);
    expect(check.checksums?.name, 'SHA256SUMS.txt');
    expect(check.asset, isNotNull);
    if (Platform.isWindows) {
      expect(check.asset!.name, endsWith('-setup.exe'));
    } else if (Platform.isLinux) {
      expect(check.asset!.name, endsWith('.AppImage'));
    }

    final current = await service.check(currentVersion: '2.0.52');
    expect(current.hasUpdate, isFalse);
  });
}
