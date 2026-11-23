import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/services/core_info.dart';

void main() {
  CoreInfo make({String declared = '', String bundled = '', bool present = true}) {
    return CoreInfo(
      id: 'mihomo',
      label: 'Mihomo',
      lib: 'libmihomo.so',
      present: present,
      declared: declared,
      bundled: bundled,
    );
  }

  test('reported drift when the marker is a different build', () {
    // The real case: versions.env said v1.19.34 while libmihomo.version.txt
    // next to the shipped .so still said v1.19.31.
    expect(
      make(declared: 'v1.19.34', bundled: 'v1.19.31').versionDrift,
      isTrue,
    );
  });

  test('no drift for an identical or prefix-compatible version', () {
    expect(
      make(declared: 'v26.11.9', bundled: 'v26.11.9').versionDrift,
      isFalse,
    );
    // sing-box label carries a suffix: "sing-box v1.14.4 (Thujia XHTTP)".
    expect(
      make(
        declared: 'sing-box v1.14.4 (Thujia XHTTP)',
        bundled: 'v1.14.4',
      ).versionDrift,
      isFalse,
    );
  });

  test('no drift when a side has nothing to compare', () {
    expect(make(declared: '', bundled: 'v1.0.0').versionDrift, isFalse);
    expect(make(declared: 'v1.0.0', bundled: '').versionDrift, isFalse);
  });

  test('parses the native payload and skips broken rows', () {
    final rows = CoreInfo.fromList(<Object?>[
      {
        'id': 'mieru',
        'label': 'Mieru',
        'lib': 'libmieru.so',
        'present': true,
        'declared': 'v3.39.0',
        'bundled': 'v3.36.1',
      },
      {'label': 'no id'},
      'garbage',
    ]);
    expect(rows, hasLength(1));
    expect(rows.single.label, 'Mieru');
    expect(rows.single.versionDrift, isTrue);
  });
}
