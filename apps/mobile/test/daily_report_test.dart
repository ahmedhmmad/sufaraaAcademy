import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/core/daily_report.dart';
import 'package:sufaraa_app/core/quran.dart';

// نفس حالات apps/web/lib/daily-report.test.ts (D180).
void main() {
  final q = Quran.parse(File('assets/quran-surahs.json').readAsStringSync());
  int idx(int s, int a) => q.index(s, a)!;
  Map<String, dynamic> w(String kind, num quarters, [int? start, int? end, String? note]) =>
      {'kind': kind, 'quarters': quarters, 'start_idx': start, 'end_idx': end, 'note': note};
  const present = {'status': 'present', 'note': null};

  test('النطاق بلا شرطة', () {
    expect(ayahRange(q, idx(18, 1), idx(18, 15)), 'الكهف من 1 إلى 15');
    expect(ayahRange(q, idx(18, 10), idx(18, 10)), 'الكهف 10');
    expect(ayahRange(q, idx(1, 7), idx(2, 5)), 'من الفاتحة 7 إلى البقرة 5');
    expect(ayahRange(q, null, 5), isNull);
  });

  test('المقدار عند غياب النطاق، والكتاب بالصفحات', () {
    expect(workText(q, w('review', 8), null), 'صفحتان');
    expect(workText(q, w('reading', 4, 12, 15), 'book'), 'من صفحة 12 إلى 15');
    expect(workText(q, w('reading', 1, 7, 7), 'pages'), 'صفحة 7');
  });

  test('الأعمدة الخمسة من سجلات اليوم', () {
    final r = reportRow(q, {
      'name': 'أحمد',
      'attendance': present,
      'work': [
        w('review', 8, idx(67, 1), idx(67, 30), 'ممتاز'),
        w('new_memorization', 2, idx(18, 1), idx(18, 15)),
        w('new_assignment', 2, idx(18, 16), idx(18, 31)),
        w('tathbeet', 4),
      ],
    });
    expect(r.memorized, 'الكهف من 1 إلى 15، تثبيت: صفحة');
    expect(r.review, 'الملك من 1 إلى 30');
    expect(r.assignment, 'الكهف من 16 إلى 31');
    expect(r.notes, 'ممتاز');
    expect(r.missing, isFalse);
  });

  test('الغائب والمعذور والمتأخر ومن لم يُسجَّل', () {
    final absent = reportRow(q, {'name': 'س', 'attendance': {'status': 'absent', 'note': null}, 'work': []});
    expect([absent.memorized, absent.review, absent.missing], ['غائب', '', false]);
    final excused = reportRow(q, {'name': 'س', 'attendance': {'status': 'excused', 'note': 'مريض'}, 'work': []});
    expect([excused.memorized, excused.notes], ['معذور', 'مريض']);
    final late = reportRow(q, {'name': 'س', 'attendance': {'status': 'late', 'note': null}, 'work': [w('review', 4)]});
    expect([late.review, late.notes], ['صفحة', 'متأخر']);
    final none = reportRow(q, {'name': 'س', 'attendance': null, 'work': []});
    expect([none.memorized, none.attendance, none.missing], ['لم يُسجَّل', 'لم يُسجَّل', true]);
    final empty = reportRow(q, {'name': 'س', 'attendance': present, 'work': []});
    expect([empty.memorized, empty.missing], ['لم يُسجَّل', true]);
  });

  test('«لم يحفظ» و«لم يراجع» (D185): نص الخلية والعلامة الحمراء، والعمل المسجَّل يغلب', () {
    final r = reportRow(q, {'name': 'س', 'attendance': {'status': 'present', 'note': null, 'missed': ['new_memorization', 'review']}, 'work': []});
    expect([r.memorized, r.review, r.missedNew, r.missedReview, r.missing], ['لم يحفظ', 'لم يراجع', true, true, false]);
    final w2 = reportRow(q, {'name': 'س', 'attendance': {'status': 'present', 'note': null, 'missed': ['review']}, 'work': [w('review', 4)]});
    expect([w2.review, w2.missedReview, w2.missedNew], ['صفحة', false, false]);
  });

  test('دمج الملاحظات المكررة وبقاء ترتيب اليوم', () {
    final r = reportRow(q, {
      'name': 'س',
      'attendance': {'status': 'present', 'note': 'جيد'},
      'work': [w('review', 4, null, null, 'جيد'), w('new_memorization', 1, null, null, ' انتبه ')],
    });
    expect(r.notes, 'جيد، انتبه');
    final rows = reportRows(q, [
      {'name': 'يوسف', 'attendance': null, 'work': []},
      {'name': 'أحمد', 'attendance': null, 'work': []},
    ]);
    expect(rows.map((x) => x.name), ['يوسف', 'أحمد']);
  });

  test('اليوم والتاريخ الميلادي والرسالة', () {
    final d = reportDate('2026-11-26');
    expect([d.weekday, d.date], ['الخميس', '26/11/2026']);
    expect(reportCaption('حلقة الفجر', '2026-11-26'), 'تقرير الحلقة اليومي: حلقة الفجر، يوم الخميس 26/11/2026');
  });
}
