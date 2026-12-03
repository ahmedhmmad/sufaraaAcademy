import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/data/local_views.dart';
import 'package:sufaraa_app/data/outbox_op.dart';

import 'local_views_test.dart' as lv;

// spec/101 (D245): الحلقة الأسبوعية في العرض دون اتصال.
Map<String, dynamic> weeklySnapshot(DateTime gen, {List<Map<String, dynamic>> weeks = const []}) {
  final s = lv.snapshot(gen);
  final c = ((s['circles'] as List).single as Map<String, dynamic>);
  c['recording_mode'] = 'weekly';
  c['weekly_attendance'] = weeks;
  return s;
}

void main() {
  final gen = DateTime(2026, 11, 20, 8); // الجمعة
  final now = DateTime(2026, 11, 20, 10);

  test('الأسبوعية خارج قائمة اليوم، وفي قائمتها مستحقة أول مرة', () {
    final v = LocalViews(weeklySnapshot(gen), const []);
    final d = v.teacherDay('2026-11-20', now);
    expect(d['circles'], isEmpty);
    final w = (d['weekly_circles'] as List).single as Map;
    expect(w['due'], true);
    expect(w['next_due'], '2026-11-20');
  });

  test('لا إقرار حضور يومي، وأيام الحلقة في الأسبوع، والسبت مفتوح', () {
    final v = LocalViews(weeklySnapshot(gen), const []);
    final d = v.circleDay(lv.circle, '2026-11-21', now.add(const Duration(days: 1)));
    expect(d['attendance_required'], false);
    expect(d['scheduled'], true);
    expect((d['students'] as List), isNotEmpty);
    // من الأحد 15 إلى السبت 21: الإثنين..الجمعة = 5 أيام
    expect((d['week'] as Map)['scheduled_days'], 5);
  });

  test('حضور الأسبوع المعلّق فوق اللقطة، والموعد التالي بعد 7 أيام', () {
    final v = LocalViews(weeklySnapshot(gen, weeks: [
      {'student_id': lv.s1, 'week_end': '2026-11-13', 'days_present': 4, 'days_absent': 1, 'version': 2},
    ]), [
      lv.op(OutboxOp.weeklyAttendance, {
        'p_circle': lv.circle,
        'p_week_end': '2026-11-20',
        'p_items': [
          {'student_id': lv.s1, 'days_present': 5, 'days_absent': 0},
        ],
      }, circleId: lv.circle, date: '2026-11-20'),
    ]);
    final d = v.circleDay(lv.circle, '2026-11-20', now);
    final s = (d['students'] as List).cast<Map>().firstWhere((x) => x['student_id'] == lv.s1);
    expect((s['weekly'] as Map)['days_present'], 5);
    expect((s['weekly'] as Map)['pending'], true);
    expect((d['week'] as Map)['last_week_end'], '2026-11-13');
    final w = v.weeklyDue(now).single;
    expect(w['last_week_end'], '2026-11-20');
    expect(w['next_due'], '2026-11-27');
    expect(w['due'], false);
  });
}
