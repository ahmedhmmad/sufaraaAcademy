import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/core/attendance_tap.dart';
import 'package:sufaraa_app/data/outbox_op.dart';

// ضغطة على الحالة الحالية مرة ثانية تلغي حضور اليوم (طلب المالك 2026-12-08)
OutboxOp _op(int seq, String type, Map<String, dynamic> p, {int attempts = 0, String status = 'pending'}) => OutboxOp(
    seq: seq, opId: 'o$seq', opType: type, payload: p, status: status, createdAt: DateTime.utc(2026, 12, 8), attempts: attempts);
Map<String, dynamic> _items(List<String> ids) => {'p_items': [for (final i in ids) {'student_id': i, 'status': 'present'}]};

void main() {
  group('مسح الحضور دون اتصال لا يضيع (مراجعة I1، I2)', () {
    test('I1: الطالب في حضور غير مرسل ليس الأخير (بعده مسح): يُحذف منه', () {
      final ops = [
        _op(1, OutboxOp.studentAttendance, _items(['A'])),
        _op(2, OutboxOp.studentAttendanceClear, {'p_students': ['B']}),
      ];
      final p = planAttendanceClear(ops, ['A'], recorded: const {});
      expect(p.rewrite, {1: null});
      expect(p.toServer, isEmpty);
    });

    test('يُحذف من كل حضور غير مرسل، والباقي فيه يبقى', () {
      final ops = [
        _op(1, OutboxOp.studentAttendance, _items(['A', 'B'])),
        _op(2, OutboxOp.studentAttendance, _items(['A'])),
      ];
      final p = planAttendanceClear(ops, ['A'], recorded: const {});
      expect(p.rewrite.keys, {1, 2});
      expect(p.rewrite[2], isNull);
      expect(((p.rewrite[1]!['p_items'] as List).single as Map)['student_id'], 'B');
    });

    test('I2: الطالب في نشاط غير مرسل: يُصفّ مسح بعده', () {
      final ops = [_op(1, OutboxOp.circleActivity, {'p_students': ['A'], 'p_absent': ['B']})];
      expect(planAttendanceClear(ops, ['A', 'B'], recorded: const {}).toServer, ['A', 'B']);
    });

    test('في حضور أُرسل، أو مسجَّل في اللقطة: يُصفّ مسح', () {
      final ops = [_op(1, OutboxOp.studentAttendance, _items(['A']), attempts: 1)];
      expect(planAttendanceClear(ops, ['A', 'C', 'D'], recorded: {'C'}).toServer, ['A', 'C']);
    });
  });

  test('بلا تسجيل: الاختيار ثم الضغط عليه ثانية يتراجع عنه', () {
    expect(attendanceAfterTap(tapped: 'present'), 'present');
    expect(attendanceAfterTap(pending: 'present', tapped: 'present'), isNull);
    expect(attendanceAfterTap(pending: 'present', tapped: 'absent'), 'absent');
  });

  test('مسجَّل: الضغط على حالته يمسح حضور اليوم', () {
    expect(attendanceAfterTap(recorded: 'absent', tapped: 'absent'), clearAttendance);
    expect(shownAttendance(recorded: 'absent', pending: clearAttendance), isNull);
  });

  test('مسجَّل وغُيّر هنا: الضغط على الجديد ثانية يمسح حضور اليوم أيضاً', () {
    expect(attendanceAfterTap(recorded: 'absent', pending: 'present', tapped: 'present'), clearAttendance);
  });

  test('بعد المسح: اختيار حالة جديدة، والعودة إلى المسجَّلة بلا تعديل', () {
    expect(attendanceAfterTap(recorded: 'absent', pending: clearAttendance, tapped: 'present'), 'present');
    expect(attendanceAfterTap(recorded: 'absent', pending: clearAttendance, tapped: 'absent'), isNull);
    expect(attendanceAfterTap(recorded: 'absent', pending: 'present', tapped: 'absent'), isNull);
  });

  // مراجعة 3: رُفضت إعادة المتقطّع «مسجّلاً» فتخطّى الخادم حضوره؛ لا يُعدّ مطبَّقاً بصمت بل يحتاج مراجعة
  group('skippedAttendanceError', () {
    test('حضور تخطّى الخادم بعض طلابه: خطأ للمراجعة', () {
      final e = skippedAttendanceError(OutboxOp.studentAttendance, {'row': {'skipped': ['s2']}});
      expect(e?['code'], 'invalid_state');
      expect((e?['details'] as Map)['reason'], 'enrollment_not_regular');
      expect((e?['details'] as Map)['student_ids'], ['s2']);
    });
    test('بلا تخطٍّ، أو عملية أخرى: لا خطأ', () {
      expect(skippedAttendanceError(OutboxOp.studentAttendance, {'row': {'skipped': []}}), isNull);
      expect(skippedAttendanceError(OutboxOp.studentAttendance, {'row': {'items': []}}), isNull);
      expect(skippedAttendanceError(OutboxOp.workCreate, {'row': {'skipped': ['s2']}}), isNull);
    });
  });
}
