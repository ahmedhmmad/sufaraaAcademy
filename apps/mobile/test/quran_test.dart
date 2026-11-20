import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/core/quran.dart';

// نفس حالات apps/web/lib/quran.test.ts (D53، والفجوة 50 §4-ح).
void main() {
  final asset = File('assets/quran-surahs.json').readAsStringSync();
  final q = Quran.parse(asset);

  test('الأصل مطابق لملف الويب', () {
    expect(asset, File('../web/lib/quran-surahs.json').readAsStringSync());
  });
  test('114 سورة و6236 آية', () {
    expect(q.surahs, hasLength(114));
    expect(q.totalAyahs, 6236);
  });
  test('الفهرس العام ذهاباً وإياباً', () {
    expect(q.index(1, 1), 1);
    expect(q.index(2, 1), 8);
    expect(q.index(114, 6), 6236);
    expect(q.index(2, 287), isNull);
    expect(q.index(115, 1), isNull);
    for (var i = 1; i <= 6236; i += 97) {
      final p = q.positionOf(i)!;
      expect(q.index(p.surah.number, p.ayah), i);
    }
  });
  test('تنسيق النطاق', () {
    expect(q.formatRange(q.index(18, 1), q.index(18, 15)), 'الكهف 1–15');
    expect(q.formatRange(q.index(1, 7), q.index(2, 5)), 'الفاتحة 7 ← البقرة 5');
    expect(q.formatRange(null, null), isNull);
  });
  test('الاقتراح: الفاتحة صفحة، والبقرة 48 صفحة، والقصير ربع، والمقلوب null', () {
    expect(q.suggestQuarters(q.index(1, 1)!, q.index(1, 7)!), 4);
    expect(q.suggestQuarters(q.index(2, 1)!, q.index(2, 286)!), 192);
    expect(q.suggestQuarters(q.index(2, 1)!, q.index(2, 1)!), 1);
    expect(q.suggestQuarters(10, 5), isNull);
  });
  test('عرض الصفحات', () {
    expect(formatPages(1), '1');
    expect(formatPages(0.25), '0.25');
    expect(formatPages(1.5), '1.5');
  });
}
