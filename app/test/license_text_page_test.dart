import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/features/settings/license_text_page.dart';

void main() {
  test('licenseParagraphs joins wrapped GPL lines into full-width blocks', () {
    const raw = '''
                    GNU GENERAL PUBLIC LICENSE

  The licenses for most software and other practical works are designed
to take away your freedom to share and change the works.  By contrast,
the GNU General Public License is intended to guarantee your freedom.

                            Preamble
''';
    final paras = licenseParagraphs(raw);
    expect(paras.first, contains('GNU GENERAL PUBLIC LICENSE'));
    final body = paras.firstWhere((p) => p.startsWith('The licenses'));
    expect(body, contains('By contrast'));
    expect(body.contains('\n'), isFalse);
    expect(paras, contains('Preamble'));
  });
}
