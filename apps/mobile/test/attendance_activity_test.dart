import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/core/daily_report.dart';
import 'package:sufaraa_app/core/quran.dart';
import 'package:sufaraa_app/data/local_views.dart';
import 'package:sufaraa_app/data/outbox_op.dart';
import 'package:sufaraa_app/widgets/enrollment_state.dart';

import 'local_views_test.dart' show circle, op, s1, snapshot;

/// D246 / spec/102: «نشاط» في الحضور (تطبيق 1.4.2)، ومنع حضور المتوقف إجازةً والمنقطع (D244)
void main() {
  final gen = DateTime(2026, 11, 20, 8);
  final now = DateTime(2026, 11, 20, 10);
  const ack = OutboxOp.teacherAttendance;
  Map<String, dynamic> of(LocalViews v, String sid) =>
      (v.circleDay(circle, '2026-11-20', now)['students'] as List).cast<Map<String, dynamic>>().firstWhere((x) => x['student_id'] == sid);

  test('نشاط الطالب المعلّق يظهر حاضراً بنصه، والغياب يزيله', () {
    final v = LocalViews(snapshot(gen), [
      op(ack, {'p_work_date': '2026-11-20'}, date: '2026-11-20'),
      op(OutboxOp.studentAttendance, {'p_circle': circle, 'p_work_date': '2026-11-20', 'p_items': [{'student_id': s1, 'status': 'present', 'activity': 'مسابقة'}]},
          circleId: circle, date: '2026-11-20'),
    ]);
    final a = of(v, s1)['attendance'] as Map;
    expect(a['status'], 'present');
    expect(a['activity'], 'مسابقة');
  });

  test('نشاط الحلقة: المختارون حاضرون بنشاط والباقون غائبون', () {
    final v = LocalViews(snapshot(gen), [
      op(ack, {'p_work_date': '2026-11-20'}, date: '2026-11-20'),
      op(OutboxOp.circleActivity, {'p_circle': circle, 'p_work_date': '2026-11-20', 'p_text': 'رحلة', 'p_students': [s1], 'p_absent': <String>[]},
          circleId: circle, date: '2026-11-20'),
    ]);
    expect((of(v, s1)['attendance'] as Map)['activity'], 'رحلة');
    final w = LocalViews(snapshot(gen), [
      op(ack, {'p_work_date': '2026-11-20'}, date: '2026-11-20'),
      op(OutboxOp.circleActivity, {'p_circle': circle, 'p_work_date': '2026-11-20', 'p_text': 'رحلة', 'p_students': <String>[], 'p_absent': [s1]},
          circleId: circle, date: '2026-11-20'),
    ]);
    expect((of(w, s1)['attendance'] as Map)['status'], 'absent');
  });

  test('التقرير اليومي: حاضر (نشاط) والنشاط بدل الحفظ', () {
    final q = Quran.parse(File('assets/quran-surahs.json').readAsStringSync());
    final r = reportRow(q, {'name': 'س', 'attendance': {'status': 'present', 'note': null, 'activity': 'رحلة'}, 'work': []});
    expect(r.attendance, 'حاضر (نشاط)');
    expect(r.memorized, 'نشاط: رحلة');
  });

  test('D244: المتوقف إجازةً والمنقطع لا يُسجَّل لهما حضور، والمتقطّع يُسجَّل', () {
    expect(isAttendanceBlocked({'attendance_state': 'lapsed'}), true);
    expect(isAttendanceBlocked({'attendance_state': 'paused', 'pause_reason': 'temporary'}), true);
    expect(isAttendanceBlocked({'attendance_state': 'paused', 'pause_reason': 'intermittent'}), true); // تعديل المالك 2026-12-08
    expect(isAttendanceBlocked({'attendance_state': 'regular'}), false);
  });
}
