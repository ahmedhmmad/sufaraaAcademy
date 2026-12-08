import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/features/reports/program_exam.dart';

// يطابق apps/web/lib/program-exam.ts وprivate.compute_exam_result.
void main() {
  final bands = [
    {'min': 0, 'label': 'راسب'},
    {'min': 60, 'label': 'جيد'},
    {'min': 90, 'label': 'ممتاز'},
  ];

  group('parseMark', () {
    test('يقبل الأرقام العربية والكسور', () {
      expect(parseMark('٨٥'), 85);
      expect(parseMark(' 72.5 '), 72.5);
    });
    test('يرفض الفارغ والمدى والحروف', () {
      expect(parseMark(''), isNull);
      expect(parseMark('101'), isNull);
      expect(parseMark('-1'), isNull);
      expect(parseMark('ab'), isNull);
    });
  });

  group('gradeFromBands', () {
    test('أعلى حد لا يتجاوز الدرجة، والنجاح عند درجة النجاح', () {
      final r = gradeFromBands(60, bands, 60);
      expect(r.grade, 'جيد');
      expect(r.passed, isTrue);
      expect(gradeFromBands(59.99, bands, 60).passed, isFalse);
      expect(gradeFromBands(59.99, bands, 60).grade, 'راسب');
      expect(gradeFromBands(100, bands, 60).grade, 'ممتاز');
    });
    test('تقريب إلى خانتين', () {
      expect(gradeFromBands(89.999, bands, 60).total, 90);
      expect(gradeFromBands(89.999, bands, 60).grade, 'ممتاز');
    });
  });

  group('buildProgramExamCandidates', () {
    final rows = [
      (id: 's1', program: 'a', next: 'b'),
      (id: 's2', program: 'a', next: 'c'),
      (id: 's3', program: 'x', next: 'b'),
      (id: 's4', program: 'a', next: ''),
      (id: 's5', program: 'a', next: 'a'),
    ];
    test('اختيار صحيح', () {
      final r = buildProgramExamCandidates(rows, ['s1', 's2']);
      expect(r.error, isNull);
      expect(r.candidates, [
        {'student_id': 's1', 'next_program': 'b'},
        {'student_id': 's2', 'next_program': 'c'},
      ]);
    });
    test('رسائل الخطأ كالويب', () {
      expect(buildProgramExamCandidates(rows, []).error, 'اختر طالباً واحداً على الأقل');
      expect(buildProgramExamCandidates(rows, ['s1', 's3']).error, 'يشترط أن يكون المختبَرون كلهم في البرنامج نفسه');
      expect(buildProgramExamCandidates(rows, ['s4']).error, 'حدّد البرنامج التالي لكل طالب مختار');
      expect(buildProgramExamCandidates(rows, ['s5']).error, 'البرنامج التالي يختلف عن برنامج الطالب الحالي');
    });
  });

  test('submissionSummary', () {
    final s = submissionSummary([
      (name: 'أ', result: {'passed': true}),
      (name: 'ب', result: {'passed': false}),
      (name: 'ج', result: null),
    ]);
    expect(s.passed, ['أ']);
    expect(s.failed, ['ب']);
    expect(s.missing, ['ج']);
  });
}
