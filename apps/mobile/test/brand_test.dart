import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/theme/brand.dart';

// AC-T6: رموز Dart تطابق apps/web/lib/brand.ts، وألوان الحالات تطابق tailwind.config.cjs.
String hex(Color c) => '#${c.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';

void main() {
  final ts = File('../web/lib/brand.ts').readAsStringSync();
  String web(String key) => RegExp("$key: '(#[0-9A-Fa-f]{6})'").firstMatch(ts)!.group(1)!.toUpperCase();

  final brand = {
    'navy': Brand.navy,
    'navyDeep': Brand.navyDeep,
    'navyLight': Brand.navyLight,
    'gold': Brand.gold,
    'goldLight': Brand.goldLight,
    'goldDark': Brand.goldDark,
    'goldText': Brand.goldText,
    'goldSoft': Brand.goldSoft,
    'ink': Brand.ink,
    'inkMuted': Brand.inkMuted,
    'line': Brand.line,
    'paper': Brand.paper,
    'white': Brand.white,
  };
  for (final e in brand.entries) {
    test('BRAND.${e.key}', () => expect(hex(e.value), web(e.key)));
  }

  final tw = File('../web/tailwind.config.cjs').readAsStringSync();
  final status = {'ok': StatusColors.ok, 'warn': StatusColors.warn, 'bad': StatusColors.bad, 'info': StatusColors.info};
  for (final e in status.entries) {
    test('حالة ${e.key}', () {
      final m = RegExp('${e.key}' r": \{ fg: '(#\w+)', bg: '(#\w+)', bd: '(#\w+)' \}").firstMatch(tw)!;
      expect([hex(e.value.fg), hex(e.value.bg), hex(e.value.bd)], [m.group(1), m.group(2), m.group(3)].map((x) => x!.toUpperCase()));
    });
  }

  test('لا قيم hex في الشاشات (lib/features و lib/widgets)', () {
    final offenders = <String>[];
    for (final dir in ['lib/features', 'lib/widgets']) {
      for (final f in Directory(dir).listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
        if (RegExp(r'Color\(0x|#[0-9A-Fa-f]{6}\b').hasMatch(f.readAsStringSync())) offenders.add(f.path);
      }
    }
    expect(offenders, isEmpty);
  });
}
