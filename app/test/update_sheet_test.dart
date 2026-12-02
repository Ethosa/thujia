import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vpn_mastery/l10n/app_strings.dart';
import 'package:vpn_mastery/services/update_service.dart';
import 'package:vpn_mastery/widgets/update_sheet.dart';

void main() {
  testWidgets('update sheet shows notes before install', (tester) async {
    final release = GithubRelease(
      tagName: 'v2.0.52',
      name: 'Thujia 2.0.52',
      body: '### Changes\n\n- OTA updates\n- Smaller artifacts',
      htmlUrl: 'https://example.invalid/v2.0.52',
      publishedAt: DateTime.utc(2026, 12, 3),
      assets: const [
        GithubAsset(
          name: 'thujia-2.0.52-arm64-v8a.apk',
          url: 'https://example.invalid/thujia.apk',
          size: 117000000,
        ),
        GithubAsset(
          name: 'SHA256SUMS.txt',
          url: 'https://example.invalid/SHA256SUMS.txt',
          size: 500,
        ),
      ],
    );
    final check = UpdateCheck(
      release: release,
      asset: release.assets.first,
      checksums: release.assets.last,
      currentVersion: '2.0.51',
      latestVersion: '2.0.52',
    );
    final service = UpdateService(
      client: MockClient((_) async => http.Response('', 500)),
    );
    addTearDown(service.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UpdateSheet(
            check: check,
            service: service,
            t: AppStrings(AppLocale.ru),
            onOpenUrl: (_) async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Доступна версия 2.0.52'), findsOneWidget);
    expect(find.text('OTA updates'), findsOneWidget);
    expect(find.text('Скачать и установить'), findsOneWidget);
    expect(find.text('Позже'), findsOneWidget);
    expect(find.textContaining('MB'), findsWidgets);
  });
}