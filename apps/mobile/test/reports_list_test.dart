// شاشة التقارير: كل شهر بعنوانه، والحال تتحدّث وحدها بعد الإرسال (ملاحظتا المالك 2027-01-02)
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:sufaraa_app/core/providers.dart';
import 'package:sufaraa_app/data/api.dart';
import 'package:sufaraa_app/features/reports/monthly_report_screen.dart';
import 'package:sufaraa_app/features/reports/reports_screen.dart';
import 'package:sufaraa_app/theme/brand.dart';
import 'package:sufaraa_app/widgets/common.dart';

final _now = DateTime.now();
final _last = DateTime(_now.year, _now.month - 1);
final _before = DateTime(_now.year, _now.month - 2);
String _p(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-01';

class _Api extends Fake implements TeacherApi {
  /// حال تقرير الشهر المنتهي على الخادم
  String? submittedAt;
  bool returned = false;

  @override
  Future<List<dynamic>> monthlyReports() async => [
        {'id': 'old', 'circle_id': 'c1', 'circle': 'حلقة أم الدرداء', 'circle_type': 'hifz', 'period': _p(_before), 'status': 'approved', 'submitted_at': null, 'students': 9},
        {'id': 'm1', 'circle_id': 'c1', 'circle': 'حلقة أم الدرداء', 'circle_type': 'hifz', 'period': _p(_last), 'status': 'draft', 'submitted_at': submittedAt, 'returned': returned, 'students': 9},
        {'id': 'm2', 'circle_id': 'c2', 'circle': 'دورة التجويد', 'circle_type': 'course', 'period': _p(_last), 'status': 'approved', 'submitted_at': null, 'students': 12},
      ];

  @override
  Future<Map<String, dynamic>> monthlyReport(String reportId) async => {
        'can_submit': submittedAt == null,
        'can_edit': submittedAt == null,
        'month_ended': true,
        'report': {'id': 'm1', 'version': 1, 'status': 'draft', 'period': _p(_last), 'lessons_done': '', 'meetings_count': null, 'submitted_at': submittedAt, 'returned': returned},
        'circle': {'id': 'c1', 'name': 'حلقة أم الدرداء', 'type': 'hifz'},
        'suggested_meetings': null,
        'rows': <Map<String, dynamic>>[],
      };

  @override
  Future<Object?> submitMonthlyReport(String reportId, int expectedVersion) async {
    submittedAt = '2027-01-02T08:00:00Z';
    returned = false;
    return null;
  }
}

Future<void> _pump(WidgetTester t, _Api api) async {
  t.view.physicalSize = const Size(860, 3000);
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  final router = GoRouter(initialLocation: '/home', routes: [
    GoRoute(path: '/home', builder: (c, _) => Scaffold(body: TextButton(onPressed: () => c.push('/reports'), child: const Text('فتح')))),
    GoRoute(path: '/reports', builder: (_, _) => const ReportsScreen()),
    GoRoute(path: '/report/:id', builder: (_, s) => MonthlyReportScreen(id: s.pathParameters['id']!)),
  ]);
  await t.pumpWidget(ProviderScope(
    overrides: [
      apiProvider.overrideWithValue(api),
      teacherDayProvider.overrideWith((ref) async => {
            'circles': [
              {'id': 'c1', 'name': 'حلقة أم الدرداء', 'type': 'hifz'},
            ],
          }),
      unreadNotificationsProvider.overrideWith((ref) async => 0),
      monthlyExtrasProvider.overrideWith((ref, key) async => (acts: <Map<String, dynamic>>[], canExport: false)),
    ],
    child: MaterialApp.router(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(scaffoldBackgroundColor: Brand.paper, fontFamily: 'Tajawal'),
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      routerConfig: router,
    ),
  ));
  await t.tap(find.text('فتح'));
  await t.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    final loader = FontLoader('Tajawal');
    for (final w in ['Regular', 'Medium', 'Bold', 'ExtraBold']) {
      loader.addFont(Future.value(ByteData.sublistView(File('assets/google_fonts/Tajawal-$w.ttf').readAsBytesSync())));
    }
    await loader.load();
  });

  testWidgets('كل شهر بعنوانه الأحدث أولاً، وكل بطاقة باسم شهرها ونوعها', (t) async {
    await _pump(t, _Api());
    final tops = [for (final m in [_now, _last, _before]) t.getTopLeft(find.text(arabicMonth(m))).dy];
    expect(tops, [...tops]..sort());
    expect(find.text('تقرير ${arabicMonth(_last)}'), findsNWidgets(2));
    expect(find.text('تقرير ${arabicMonth(_before)}'), findsOneWidget);
    expect(find.text('الشهر الجاري، تُرسل تقاريره بعد نهايته'), findsOneWidget);
    expect(find.text('بانتظار إرسالك: 1'), findsOneWidget);
    expect(find.text('اعتُمدت كلها'), findsOneWidget);
    expect(find.byType(KindTag), findsNWidgets(3));
    //SHOT
  });

  testWidgets('بعد الإرسال والرجوع تظهر «ينتظر الاعتماد» دون تحديث يدوي', (t) async {
    await _pump(t, _Api());
    expect(find.text('لم يُرسل'), findsOneWidget);
    await t.tap(find.text('لم يُرسل'));
    await t.pumpAndSettle();
    await t.tap(find.text('إرسال للاعتماد'));
    await t.pumpAndSettle();
    await t.tap(find.text('إرسال'));
    await t.pumpAndSettle(const Duration(seconds: 5));
    Navigator.of(t.element(find.byType(MonthlyReportScreen))).pop();
    await t.pumpAndSettle();
    expect(find.byType(ReportsScreen), findsOneWidget);
    expect(find.text('ينتظر الاعتماد'), findsOneWidget);
    expect(find.text('لم يُرسل'), findsNothing);
    expect(find.text('أُرسلت كلها'), findsOneWidget);
  });

  testWidgets('ما أعاده المشرف يظهر عند فتح التقرير من جديد', (t) async {
    final api = _Api()..submittedAt = '2027-01-02T08:00:00Z';
    await _pump(t, api);
    await t.tap(find.text('ينتظر الاعتماد'));
    await t.pumpAndSettle();
    Navigator.of(t.element(find.byType(MonthlyReportScreen))).pop();
    await t.pumpAndSettle();
    Navigator.of(t.element(find.byType(ReportsScreen))).pop();
    await t.pumpAndSettle();
    api
      ..submittedAt = null
      ..returned = true;
    await t.tap(find.text('فتح'));
    await t.pumpAndSettle();
    await t.tap(find.text('أُعيد إليك'));
    await t.pumpAndSettle();
    expect(find.text('إرسال للاعتماد'), findsOneWidget);
  });
}
