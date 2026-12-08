import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/core/attendance_tap.dart';

// ضغطة على الحالة الحالية مرة ثانية تلغي حضور اليوم (طلب المالك 2026-12-08)
void main() {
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
}
