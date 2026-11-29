import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/core/quran.dart';
import 'package:sufaraa_app/core/work_overlap.dart';

// نفس حالات apps/web/lib/work-overlap.test.ts
void main() {
  final q = Quran.parse(File('assets/quran-surahs.json').readAsStringSync());
  int i(int s, int a) => q.index(s, a)!;

  test('البقرة 1–25 بعد 1–20 متداخل، و21–30 غير متداخل، والآية المشتركة تداخل', () {
    expect(rangesOverlap(q, i(2, 1), i(2, 25), i(2, 1), i(2, 20)), isTrue);
    expect(rangesOverlap(q, i(2, 21), i(2, 30), i(2, 1), i(2, 20)), isFalse);
    expect(rangesOverlap(q, i(2, 20), i(2, 30), i(2, 1), i(2, 20)), isTrue);
  });

  test('العابر إلى سورة قبله (D161): النازعات 40 ← النبأ 5', () {
    final s = i(79, 40), e = i(78, 5);
    expect(rangeSpans(q, s, e), [(i(79, 40), i(79, 46)), (i(78, 1), i(78, 5))]);
    expect(rangesOverlap(q, s, e, i(78, 3), i(78, 10)), isTrue);
    expect(rangesOverlap(q, s, e, i(78, 6), i(78, 40)), isFalse);
    expect(rangesOverlap(q, s, e, i(79, 1), i(79, 39)), isFalse);
    expect(rangesOverlap(q, i(80, 1), i(78, 1), i(79, 10), i(79, 12)), isTrue); // يشمل النازعات كاملة
  });

  test('أحدث عمل من النوع نفسه فقط، وبلا موضع لا يُقارن، والنص', () {
    final past = <PastRange>[
      (kind: 'review', start: i(2, 1), end: i(2, 20), date: '2026-11-29'),
      (kind: 'new_memorization', start: null, end: null, date: '2026-11-28'),
      (kind: 'new_memorization', start: i(2, 1), end: i(2, 20), date: '2026-11-27'),
      (kind: 'new_memorization', start: i(2, 5), end: i(2, 8), date: '2026-11-20'),
    ];
    final hit = findOverlap(q, 'new_memorization', i(2, 1), i(2, 25), past);
    expect(hit?.date, '2026-11-27');
    expect(findOverlap(q, 'tathbeet', i(2, 1), i(2, 25), past), isNull);
    expect(findOverlap(q, 'new_memorization', i(2, 30), i(2, 40), past), isNull);
    expect(overlapWarning(q, 'الحفظ', i(2, 1), i(2, 25), hit!), 'الحفظ: البقرة 1–25 يتداخل مع ما سُجّل له يوم 2026-11-27 (البقرة 1–20). هل تحفظه مع ذلك؟');
  });
}
