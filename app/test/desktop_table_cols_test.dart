import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/widgets/desktop_table_cols.dart';

void main() {
  test('resize keeps the pair sum and respects mins', () {
    final w = {'name': 200.0, 'ping': 120.0};
    desktopColsResize(w, 'name', 'ping', 40);
    expect(w['name']! + w['ping']!, 320);
    expect(w['name'], 240);
    desktopColsResize(w, 'name', 'ping', 1000);
    expect(w['ping'], kDesktopColMin['ping']);
    expect(w['name']! + w['ping']!, 320);
    desktopColsResize(w, 'name', 'ping', -1000);
    expect(w['name'], kDesktopColMin['name']);
    expect(w['name']! + w['ping']!, 320);
  });

  test('fit scales columns to the available width', () {
    final out = desktopColsFit(
      ['name', 'ping'],
      {'name': 200, 'ping': 100},
      450,
    );
    expect(out['name']! + out['ping']!, closeTo(450, 0.5));
  });

  test('applyFit keeps user proportions instead of defaults', () {
    final w = {'name': 400.0, 'ping': 80.0, 'speed': 70.0};
    desktopColsApplyFit(w, ['name', 'ping', 'speed'], 1100);
    expect(w['name']! + w['ping']! + w['speed']!, closeTo(1100, 0.5));
    expect(w['name']! / w['ping']!, closeTo(400 / 80, 0.08));
    expect(w['name']!, greaterThan(700));
  });

  test('full table columns include index, type, address and port', () {
    expect(desktopColIds(simple: false, showSpeed: false), [
      'index',
      'name',
      'type',
      'address',
      'port',
      'ping',
    ]);
    expect(desktopColIds(simple: true, showSpeed: false), [
      'index',
      'name',
      'ping',
    ]);
  });
}
