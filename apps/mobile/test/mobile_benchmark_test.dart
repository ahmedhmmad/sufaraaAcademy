import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/data/local_views.dart';

import 'local_views_test.dart' as fixture;

String ymd(DateTime date) => date.toIso8601String().substring(0, 10);
void main() {
  test('local circle and student history benchmark', () {
    final now = DateTime.now();
    final date = ymd(now);
    final snap = fixture.snapshot(now);
    snap['can_record_past_day'] = true;
    final c = snap['circles'][0];
    c['slots'] = [
      for (int i = 1; i <= 7; i++) {'weekday': i},
    ];
    c['closed_days'] = [];
    c['cancellations'] = [];
    c['teaching'] = [
      {'valid_from': '2000-01-01'},
    ];
    c['students'] = [
      for (int i = 0; i < 60; i++)
        <String, dynamic>{
          'student_id': 's$i',
          'name': 'student',
          'program': 'hifz',
        },
    ];
    c['work'] = [
      for (int d = 0; d < 7; d++)
        for (int i = 0; i < 60; i++)
          for (int j = 0; j < 3; j++)
            <String, dynamic>{
              'student_id': 's$i',
              'work_date': ymd(now.subtract(Duration(days: d))),
              'kind': 'review',
              'program': 'hifz',
              'id': '$i-$d-$j',
            },
    ];
    final v = LocalViews(snap, []);
    void run(String label, int n, int Function() fn) {
      final expected = fn();
      expect(expected, greaterThan(0));
      for (int i = 0; i < 20; i++) {
        fn();
      }
      final times = <int>[];
      for (int k = 0; k < 7; k++) {
        int sum = 0;
        final sw = Stopwatch()..start();
        for (int i = 0; i < n; i++) {
          sum += fn();
        }
        times.add(sw.elapsedMicroseconds);
        expect(sum, expected * n);
      }
      // ignore: avoid_print
      print('BENCH $label count=$expected n=$n us=$times');
    }

    run(
      'circle',
      300,
      () => (v.circleDay(fixture.circle, date, now)['students'] as List).length,
    );
    run(
      'history',
      50,
      () => v
          .workHistory(fixture.circle, 's1', 'hifz', pendingOnly: false)
          .length,
    );
  });
}
