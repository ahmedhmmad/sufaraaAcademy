import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/core/next_start.dart';
import 'package:sufaraa_app/core/quran.dart';

// نفس حالات apps/web/lib/reports/next-start.test.ts وجزء النطاق من notes-range.test.ts (D106).
void main() {
  final q = Quran.parse(File('assets/quran-surahs.json').readAsStringSync());
  ({int surah, int ayah, bool desc, String after})? s(String? notes) {
    final r = nextStartFromNotes(q, notes);
    return r == null ? null : (surah: r.surah, ayah: r.ayah, desc: r.descending, after: r.after);
  }

  test('nextAfter أمامي وعكسي ويرفض الخارج', () {
    expect(nextAfter(q, 46, 5, false), (surah: 46, ayah: 6));
    expect(nextAfter(q, 1, 7, false), (surah: 2, ayah: 1));
    expect(nextAfter(q, 114, 6, false), isNull);
    expect(nextAfter(q, 114, 6, true), (surah: 113, ayah: 1));
    expect(nextAfter(q, 1, 7, true), isNull);
    expect(nextAfter(q, 1, 8, false), isNull);
  });

  test('من نطاق مكتوب في الملاحظات', () {
    expect(s('من الفتح 24 إلى الأحقاف 5 · الحفظ ممتاز'), (surah: 46, ayah: 6, desc: true, after: 'إلى الأحقاف 5'));
    expect(s('من الأحقاف 1 إلى الأحقاف 5')?.desc, isFalse);
    expect(s('من الناس 1 إلى الجن 5'), (surah: 72, ayah: 6, desc: true, after: 'إلى الجن 5'));
  });

  test('حالة الطالبة في الويب: «إلى النساء 176» ← المائدة 1', () {
    expect(s('من البقرة 1 إلى النساء 176 · الحفظ بالكامل: 5'), (surah: 5, ayah: 1, desc: false, after: 'إلى النساء 176'));
    // نص ملاحظتها الفعلي في تقرير أكتوبر 2026 (صيغة نموذج المعلمين المستورد)
    expect(s('المنهج: حفظ · آخر ما وصل إليه: النساء176 · الأجزاء المحفوظة: 5 · العمر: 35'), (surah: 5, ayah: 1, desc: false, after: 'إلى النساء 176'));
  });

  test('الصيغ الأخرى: آخر ما وصل إليه، وتمت، والقوسان، والفاصل، والمكرر، والإملاء', () {
    expect(s('المنهج: حفظ · آخر ما وصل إليه: القيامة 19 · العمر: 12')?.surah, 75);
    expect(s('آخر ما وصل إليه: النساء14')?.ayah, 15);
    expect(s('آخر ما وصل إليه: القيامة تمت'), (surah: 76, ayah: 1, desc: false, after: 'إلى القيامة 40'));
    expect(s('من الناس(1) إلى الفلق( 5)'), (surah: 112, ayah: 1, desc: true, after: 'إلى الفلق 5'));
    expect(s('من البقرة - 1 إلى البقرة، آية 25')?.ayah, 26);
    expect(s('من الزمر الزمر 1 إلى الزمر 5')?.ayah, 6);
    expect(s('من الانشقاق 1 إلى الانشقاق 20')?.surah, 84);
    expect(s('من سبا 1 إلى سبا تمت'), (surah: 35, ayah: 1, desc: false, after: 'إلى سبأ 54'));
  });

  test('لا اقتراح إن كانت الآية ناقصة أو النطاق خاطئاً أو لا نطاق', () {
    expect(s('من التكوير إلى النبأ'), isNull);
    expect(s('من الناس 1 إلى العصر 9'), isNull);
    expect(s('من الفجر 1 إلى سورة وهمية 3'), isNull);
    expect(s('من صفحة 4 إلى صفحة 21'), isNull);
    expect(s('طالبة جديدة'), isNull);
    expect(s(null), isNull);
  });

  test('أحدث تقرير فيه نطاق', () {
    expect(latestReportStart(q, ['طالبة جديدة', 'من البقرة 1 إلى البقرة 5'])?.ayah, 6);
  });
}
