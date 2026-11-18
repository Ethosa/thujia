import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/l10n/app_strings.dart';
import 'package:vpn_mastery/services/ping_service.dart';
import 'package:vpn_mastery/widgets/ping_progress_banner.dart';

void main() {
  test('formatDuration clocks minutes and hours', () {
    expect(PingProgressBanner.formatDuration(Duration.zero), '0:00');
    expect(PingProgressBanner.formatDuration(const Duration(seconds: 65)), '1:05');
    expect(
      PingProgressBanner.formatDuration(const Duration(hours: 1, minutes: 2, seconds: 3)),
      '1:02:03',
    );
  });

  test('ping progress phase labels are non-empty', () {
    final ru = AppStrings(AppLocale.ru);
    final en = AppStrings(AppLocale.en);
    for (final phase in PingProgressPhase.values) {
      expect(ru.pingProgressPhase(phase), isNotEmpty);
      expect(en.pingProgressPhase(phase), isNotEmpty);
    }
    expect(ru.pingProgressEta('1:20'), contains('осталось'));
    expect(en.pingProgressEta('1:20'), contains('left'));
  });
}
