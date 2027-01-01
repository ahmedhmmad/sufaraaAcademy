import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/core/providers.dart';
import 'package:sufaraa_app/core/recording_day.dart';
import 'package:sufaraa_app/data/local_views.dart';
import 'package:sufaraa_app/data/outbox_op.dart';

// الجلسة الواحدة لا تنقسم على يومين: يوم الرصد يتبع أمس حتى 4:00 فجراً ما دام رصده لم يكتمل.
Map<String, dynamic> snap({bool acknowledged = true, List<Map<String, dynamic>> attendance = const [], List<Map<String, dynamic>> work = const [], String? state, String type = 'hifz', String mode = 'daily'}) => {
      'generated_at': DateTime(2026, 12, 30, 23).toUtc().toIso8601String(),
      'backdate_days': 24,
      'teacher_attendance': [if (acknowledged) {'work_date': '2026-12-30', 'status': 'present'}],
      'circles': [
        {
          'id': 'c1', 'name': 'الخامس', 'type': type, 'recording_mode': mode,
          'teaching': [{'valid_from': '2026-01-01', 'valid_to': null}],
          'slots': [for (var d = 1; d <= 7; d++) {'weekday': d, 'valid_from': '2026-01-01', 'valid_to': null}],
          'students': [
            {'student_id': 's1', 'name': 'يوسف', 'start_date': '2026-01-01', 'end_date': null, 'attendance_state': state, 'open_assignments': []},
          ],
          'attendance': attendance,
          'work': work,
        },
      ],
    };
const present = {'student_id': 's1', 'work_date': '2026-12-30', 'status': 'present', 'version': 1};
const reading = {'id': 'w1', 'student_id': 's1', 'work_date': '2026-12-30', 'kind': 'reading', 'quarters': 8, 'version': 1};

void main() {
  test('حدّ اليوم 4:00 فجراً', () {
    expect(recordingDay(DateTime(2026, 12, 30, 23, 58)), '2026-12-30');
    expect(recordingDay(DateTime(2026, 12, 31, 3, 59)), '2026-12-30');
    expect(recordingDay(DateTime(2026, 12, 31, 4)), '2026-12-31');
    expect(recordingDay(DateTime(2027, 1, 1, 1)), '2026-12-31');
  });

  group('ما بقي من رصد اليوم', () {
    int left(Map<String, dynamic> s, [List<OutboxOp> ops = const []]) => LocalViews(s, ops).unfinished('2026-12-30');
    test('بلا إقرار حضور: لم يبدأ الرصد', () => expect(left(snap(acknowledged: false)), 0));
    test('بلا حضور، أو حاضر بلا عمل', () {
      expect(left(snap()), 1);
      expect(left(snap(attendance: [present])), 1);
    });
    test('مكتمل: عمل أو غياب أو نشاط أو لم يحفظ', () {
      expect(left(snap(attendance: [present], work: [reading])), 0);
      expect(left(snap(attendance: [{...present, 'status': 'absent'}])), 0);
      expect(left(snap(attendance: [{...present, 'activity': 'رسم'}])), 0);
      expect(left(snap(attendance: [{...present, 'missed': ['review']}])), 0);
    });
    test('المتوقف والحلقة الأسبوعية لا يُنتظران، والدورة يكفيها الحضور', () {
      expect(left(snap(state: 'paused')), 0);
      expect(left(snap(mode: 'weekly')), 0);
      expect(left(snap(type: 'course', attendance: [present])), 0);
    });
  });

  group('يوم الجلسة', () {
    late DateTime now;
    late Map<String, dynamic> data;
    ProviderContainer open() {
      final c = ProviderContainer(overrides: [
        clockProvider.overrideWithValue(() => now),
        localViewsProvider.overrideWith((ref) async {
          ref.watch(dataVersionProvider);
          return LocalViews(data, const []);
        }),
      ]);
      addTearDown(c.dispose);
      c.listen(selectedYmdProvider, (_, _) {});
      return c;
    }

    Future<String> day(ProviderContainer c) async {
      await c.read(localViewsProvider.future);
      await c.pump();
      return c.read(selectedYmdProvider);
    }

    test('جلسة تعبر منتصف الليل تبقى على يومها، ولو اكتمل الرصد فيها', () async {
      now = DateTime(2026, 12, 30, 23, 58);
      data = snap();
      final c = open();
      expect(await day(c), '2026-12-30');
      now = DateTime(2026, 12, 31, 0, 5);
      data = snap(attendance: [present], work: [reading]);
      c.read(dataVersionProvider.notifier).bump();
      expect(await day(c), '2026-12-30');
    });

    test('فُتح التطبيق بعد منتصف الليل: يكمل أمس إن لم يكتمل، وإلا اليوم الجديد', () async {
      now = DateTime(2026, 12, 31, 0, 10);
      data = snap();
      expect(await day(open()), '2026-12-30');
      data = snap(attendance: [present], work: [reading]);
      expect(await day(open()), '2026-12-31');
      data = snap(acknowledged: false);
      expect(await day(open()), '2026-12-31');
    });

    test('اختيار «ابدأ اليوم الجديد» ليلاً يثبت', () async {
      now = DateTime(2026, 12, 31, 0, 10);
      data = snap();
      final c = open();
      await day(c);
      c.read(recordingDayProvider.notifier).choose(now);
      c.read(dataVersionProvider.notifier).bump();
      expect(await day(c), '2026-12-31');
    });

    test('التطبيق مفتوح حتى الصباح: ينتقل إلى اليوم الجديد بعد 4:00، ويسقط الاختيار القديم', () async {
      now = DateTime(2026, 12, 30, 20);
      data = snap();
      final c = open();
      await day(c);
      c.read(recordingDayProvider.notifier).choose(DateTime(2026, 12, 28));
      expect(await day(c), '2026-12-28');
      now = DateTime(2026, 12, 31, 4);
      c.read(recordingDayProvider.notifier).check();
      expect(await day(c), '2026-12-31');
    });

    test('ما كُتب ولم يُحفظ يبقى على يومه حتى يُحفظ', () async {
      now = DateTime(2026, 12, 31, 3, 50);
      data = snap();
      final c = open();
      await day(c);
      var dirty = true;
      bool guard() => dirty;
      c.read(daySessionProvider).guards.add(guard);
      now = DateTime(2026, 12, 31, 4, 5);
      c.read(recordingDayProvider.notifier).check();
      c.read(dataVersionProvider.notifier).bump();
      expect(await day(c), '2026-12-30');
      dirty = false;
      c.read(recordingDayProvider.notifier).check();
      expect(await day(c), '2026-12-31');
    });
  });
}
