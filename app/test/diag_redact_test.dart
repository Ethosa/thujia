import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/services/diag_redact.dart';

void main() {
  test('redactUriForLog hides mtproto secret', () {
    const uri =
        'tg://proxy?server=1.2.3.4&port=443&secret=deadbeef';
    expect(redactUriForLog(uri), isNot(contains('deadbeef')));
    expect(redactUriForLog(uri), contains('secret='));
  });
}
