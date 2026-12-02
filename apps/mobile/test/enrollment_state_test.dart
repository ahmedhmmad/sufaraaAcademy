import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/core/daily_report.dart';
import 'package:sufaraa_app/data/local_views.dart';
import 'package:sufaraa_app/data/outbox_op.dart';
import 'package:sufaraa_app/widgets/enrollment_state.dart';

import 'local_views_test.dart' show circle, op, s1, snapshot;

/// D243 / spec/100 المرحلة هـ: حالة التسجيل في التطبيق
void main() {
  final gen = DateTime(2026, 11, 20, 8);
  final now = DateTime(2026, 11, 20, 10);
  const ack = OutboxOp.teacherAttendance;

  Map<String, dynamic> snap() {
    final s = snapshot(gen);
    final students = ((s['circles'] as List).first as Map)['students'] as List;
    (students[0] as Map<String, Object?>).addAll(<String, Object?>{'enrollment_id': 'e1', 'attendance_state': 'lapsed'});
    (students[1] as Map<String, Object?>).addAll(<String, Object?>{'enrollment_id': 'e2', 'attendance_state': 'regular'});
    return s;
  }

  test('الحالة من اللقطة تصل إلى كشف اليوم', () {
    final v = LocalViews(snap(), [op(ack, {'p_work_date': '2026-11-20'}, date: '2026-11-20')]);
    final st = (v.circleDay(circle, '2026-11-20', now)['students'] as List).cast<Map<String, dynamic>>();
    expect(st.firstWhere((x) => x['student_id'] == s1)['attendance_state'], 'lapsed');
    expect(st.firstWhere((x) => x['student_id'] == s1)['enrollment_id'], 'e1');
  });

  test('التغيير المعلّق يظهر فوراً «بانتظار الإرسال»، والأحدث يغلب', () {
    final v = LocalViews(snap(), [
      op(ack, {'p_work_date': '2026-11-20'}, date: '2026-11-20'),
      op(OutboxOp.enrollmentState, {'p_enrollment': 'e1', 'p_state': 'regular', 'p_reason': 'أ'}, circleId: circle),
      op(OutboxOp.enrollmentState,
          {'p_enrollment': 'e1', 'p_state': 'paused', 'p_pause_reason': 'temporary', 'p_expected_return': '2026-12-01', 'p_reason': 'سفر'},
          circleId: circle),
    ]);
    final b = (v.circleDay(circle, '2026-11-20', now)['students'] as List).cast<Map<String, dynamic>>().firstWhere((x) => x['student_id'] == s1);
    expect(enrollmentStateKey(b), 'paused/temporary');
    expect(b['expected_return'], '2026-12-01');
    expect(b['state_pending'], true);
  });

  test('الترتيب: المسجّلون ثم المتوقفون ثم المنقطعون، ويحفظ الترتيب داخلهم', () {
    final xs = sortByEnrollmentState([
      {'name': 'أ', 'attendance_state': 'lapsed'},
      {'name': 'ب', 'attendance_state': 'regular'},
      {'name': 'ج', 'attendance_state': 'paused'},
      {'name': 'د'},
    ]);
    expect(xs.map((x) => x['name']), ['ب', 'د', 'ج', 'أ']);
    expect(isRegularEnrollment({'name': 'د'}), true);
  });

  test('رمز الحالة بعد الاسم في التقرير اليومي', () {
    expect(stateMark({'attendance_state': 'lapsed'}), '○');
    expect(stateMark({'attendance_state': 'paused', 'pause_reason': 'temporary'}), '◔');
    expect(stateMark({'attendance_state': 'paused', 'pause_reason': 'intermittent'}), '◑');
    expect(stateMark({'attendance_state': 'regular'}), '');
  });
}
