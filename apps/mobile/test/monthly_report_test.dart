// التقرير الشهري في التطبيق كالويب (D162): المؤشرات والأنشطة وأزرار التنزيل والإرسال لمن يملك التصدير
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/features/reports/monthly_report_screen.dart';
import 'package:sufaraa_app/theme/brand.dart';

Map<String, dynamic> _d(String status) => {
      'report': {'id': 'm1', 'version': 1, 'status': status, 'period': '2026-10-01', 'lessons_done': 'سورة الملك', 'meetings_count': 12},
      'circle': {'id': 'c1', 'name': 'حلقة أم الدرداء', 'type': 'hifz'},
      'can_edit': status == 'draft',
      'suggested_meetings': 12,
      'rows': [
        {'student_id': 's1', 'name': 'آية أحمد', 'new_quarters': 8, 'review_quarters': 16, 'attendance_days': 10, 'teacher_notes': 'ممتازة'},
        {'student_id': 's2', 'name': 'سلسبيل', 'new_quarters': 0, 'review_quarters': 4, 'attendance_days': 8, 'teacher_notes': null},
      ],
    };

Widget _app(String status, {bool canExport = true}) => ProviderScope(
      overrides: [
        monthlyReportProvider('m1').overrideWith((ref) async => _d(status)),
        monthlyExtrasProvider('c1|2026-10-01').overrideWith((ref) async => (
              acts: [
                {'id': 'a1', 'date': '2026-10-15', 'kind_ar': 'رحلة', 'title': 'رحلة تحفيزية', 'status': 'done', 'attendees': 14, 'teacher_report': 'تمت بنجاح', 'reason': null, 'honorees': []},
              ],
              canExport: canExport,
            )),
      ],
      child: MaterialApp(
        theme: ThemeData(scaffoldBackgroundColor: Brand.paper),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
        home: const MonthlyReportScreen(id: 'm1'),
      ),
    );

void main() {
  Future<void> pump(WidgetTester t, Widget w) async {
    t.view.physicalSize = const Size(860, 4000);
    t.view.devicePixelRatio = 2;
    await t.pumpWidget(w);
    await t.pumpAndSettle();
  }

  for (final status in ['draft', 'approved']) {
    testWidgets('التقرير $status: المؤشرات والأنشطة وأزرار التنزيل والإرسال', (t) async {
      await pump(t, _app(status));
      expect(find.text(status == 'approved' ? 'معتمد' : 'مسودة'), findsOneWidget);
      expect(find.text('1 من 2'), findsOneWidget);
      expect(find.text('رحلة تحفيزية'), findsOneWidget);
      for (final l in ['تنزيل PDF', 'تنزيل Excel', 'إرسال PDF', 'إرسال Excel']) {
        expect(find.text(l), findsOneWidget);
      }
      expect(find.text('حفظ الملخص'), status == 'draft' ? findsOneWidget : findsNothing);
    });
  }

  testWidgets('بلا صلاحية تصدير: لا أزرار', (t) async {
    await pump(t, _app('approved', canExport: false));
    expect(find.text('تنزيل PDF'), findsNothing);
  });
}
