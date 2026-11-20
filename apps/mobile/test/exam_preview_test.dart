import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/features/reports/exam_sheet_screen.dart';

// معاينة المجموع بنفس صيغة private.compute_exam_result، وبقالب اختبار الجزء في pgTAP 13_exams.
void main() {
  final snapshot = jsonDecode('''{
    "criteria": {"items":[{"key":"hifz","label":"الحفظ","weight":60,"max":60},{"key":"tajweed","label":"التجويد","weight":20,"max":20},
                          {"key":"performance","label":"الأداء","weight":20,"max":20}],
                 "penalties":{"mistake":2,"hesitation":0.5},"pass_mark":60},
    "grade_bands": [{"min":90,"label":"ممتاز"},{"min":80,"label":"جيد جداً"},{"min":70,"label":"جيد"},{"min":60,"label":"مقبول"},{"min":0,"label":"راسب"}]
  }''') as Map<String, dynamic>;

  test('الدرجات ناقص الخصم، والتقدير من الحدود', () {
    final r = previewExamTotal(snapshot, {'hifz': 55, 'tajweed': 18, 'performance': 20}, 2, 1);
    expect(r.total, 88.5);
    expect(r.grade, 'جيد جداً');
  });
  test('لا ينزل عن صفر', () {
    final r = previewExamTotal(snapshot, {'hifz': 0, 'tajweed': 0, 'performance': 0}, 10, 0);
    expect(r.total, 0);
    expect(r.grade, 'راسب');
  });
  test('الكاملة 100 ممتاز', () {
    final r = previewExamTotal(snapshot, {'hifz': 60, 'tajweed': 20, 'performance': 20}, 0, 0);
    expect(r.total, 100);
    expect(r.grade, 'ممتاز');
  });
}
