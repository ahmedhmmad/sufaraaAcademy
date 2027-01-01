import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/core/quran.dart';

// نفس حالات apps/web/lib/quran.test.ts (D53، والفجوة 50 §4-ح).
void main() {
  final asset = File('assets/quran-surahs.json').readAsStringSync();
  final pages = File('assets/quran-pages.json').readAsStringSync();
  final q = Quran.parse(asset, pages: pages);

  test('صفحات الآيات مطابقة لملف الويب، والمقدار من صفحة كل آية (D185)', () {
    expect(pages, File('../web/lib/quran-pages.json').readAsStringSync());
    expect(q.suggestQuarters(1, 148), 84); // الجزء الأول 21 صفحة
    expect(q.suggestQuarters(q.index(2, 1)!, q.index(2, 5)!), 4); // الصفحة الثانية كاملة
    expect(q.suggestQuarters(1, 6236), 604 * 4);
  });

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
  test('الاقتراح: الفاتحة صفحة، والبقرة 48 صفحة، والقصير ربع، والمقلوب داخل السورة null (والعابر إلى سورة قبله صالح، D161)', () {
    expect(q.suggestQuarters(q.index(1, 1)!, q.index(1, 7)!), 4);
    expect(q.suggestQuarters(q.index(2, 1)!, q.index(2, 286)!), 192);
    expect(q.suggestQuarters(q.index(2, 1)!, q.index(2, 1)!), 1);
    expect(q.suggestQuarters(q.index(2, 10)!, q.index(2, 5)!), isNull);
  });
  test('عرض الصفحات', () {
    expect(formatPages(1), '1');
    expect(formatPages(0.25), '0.25');
    expect(formatPages(1.5), '1.5');
  });

  test('الختم: لا حفظ تالياً بعد آخر التسلسل، ومن بدأ من وسطه يُكمل (كالويب)', () {
    bool k(int s, int a, String dir, int start, [int done = 80]) => q.khatmReached(
        q.nextAyahIdx(q.index(s, a)!, dir), {'direction': dir, 'start_juz': start, 'quarters_in_current_juz': done, 'juz_limit_quarters': 80});
    expect(k(1, 7, 'desc', 30), true);
    expect(k(114, 6, 'asc', 1), true);
    expect(k(114, 6, 'asc', 26), false);
    expect(k(1, 6, 'desc', 30), false);
    expect(k(1, 7, 'desc', 30, 40), false);
    expect(q.khatmReached(null, null), false);
  });

  test('الموضع التالي في اتجاه الطالب (D161، أمثلة المالك كالويب والخادم)', () {
    String? pos(int? i) => i == null ? null : '${q.positionOf(i)!.surah.name} ${q.positionOf(i)!.ayah}';
    expect(pos(q.nextAyahIdx(q.index(79, 46)!, 'desc')), 'النبأ 1');
    expect(pos(q.nextAyahIdx(q.index(78, 21)!, 'desc')), 'النبأ 22');
    expect(pos(q.nextAyahIdx(q.index(78, 40)!, 'desc')), 'المرسلات 1');
    expect(pos(q.nextAyahIdx(q.index(76, 25)!, 'desc')), 'الإنسان 26');
    expect(pos(q.nextAyahIdx(q.index(2, 26)!, 'asc')), 'البقرة 27');
    expect(pos(Quran.juzStart[28]), 'الملك 1');
    final s = q.startAfter(null, 'desc', 30)!;
    expect('${s.surah.name} ${s.ayah}', 'الناس 1');
    expect(q.suggestQuarters(q.index(100, 11)!, q.index(97, 1)!), greaterThan(0));
    expect(q.suggestQuarters(q.index(2, 10)!, q.index(2, 5)!), isNull);
  });
}
