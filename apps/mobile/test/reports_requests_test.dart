// شاشات م-د (D158): الكشوف الجدولية من الخادم، والطلبات
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/core/providers.dart';
import 'package:sufaraa_app/features/reports/report_table_screen.dart';
import 'package:sufaraa_app/features/requests/requests_screen.dart';
import 'package:sufaraa_app/theme/brand.dart';

final _report = {
  'title': 'كشف حضور الطلاب',
  'meta': [['الحلقة', 'حلقة أم الدرداء'], ['الشهر', 'نوفمبر 2026']],
  'note': '✓ حاضر · م متأخر · غ غائب · ع معذور',
  'sections': [
    {
      'headers': ['م', 'الطالب/ـة', '1\nالأحد', '2\nالاثنين', '6\nالجمعة', 'حاضر', 'غائب', 'نسبة\nالحضور'],
      'rows': [[1, 'آلاء الطناني', '✓', '✓', '–', 2, 0, '100%'], [2, 'آمال حمدي محارب', '✓', 'غ', '–', 1, 1, '50%'], [3, 'آية أحمد محمود', 'م', '✓', '–', 2, 0, '100%']],
      'fridays': [4],
      'verticalHeads': [2, 3, 4],
    }
  ],
};
final _reqs = [
  {'id': 'r1', 'title': 'مصاحف للحلقة', 'status': 'in_review', 'priority': 'urgent', 'number': 'REQ-2026-014'},
  {'id': 'r2', 'title': 'سبورة بيضاء', 'status': 'returned', 'priority': 'normal', 'number': 'REQ-2026-011'},
];
final _detail = {
  'request': {'id': 'r2', 'title': 'سبورة بيضاء', 'status': 'returned', 'priority': 'normal', 'number': 'REQ-2026-011', 'requester_id': 'u1',
              'decision_note': 'حدّد المقاس المطلوب', 'justification': 'للشرح في الحلقة', 'needed_by': '2026-12-01'},
  'items': [{'name': 'سبورة بيضاء', 'quantity': 1, 'unit': 'قطعة', 'unit_price': 120, 'note': null, 'approved_quantity': null}],
  'events': [{'action': 'submitted', 'note': null, 'created_at': '2026-11-20T08:00:00Z'}, {'action': 'returned', 'note': 'حدّد المقاس', 'created_at': '2026-11-21T08:00:00Z'}],
};

Widget _app(Widget child) => ProviderScope(
      overrides: [
        myCirclesProvider.overrideWith((ref) async => [{'id': 'c1', 'name': 'حلقة أم الدرداء'}]),
        reportTableProvider.overrideWith((ref, a) async => _report),
        myRequestsProvider.overrideWith((ref) async => _reqs),
        requestDetailProvider('r2').overrideWith((ref) async => _detail),
        currentUidProvider.overrideWithValue('u1'),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(scaffoldBackgroundColor: Brand.paper, colorScheme: ColorScheme.fromSeed(seedColor: Brand.navy)),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
        home: child,
      ),
    );

void main() {
  Future<void> pump(WidgetTester t, Widget w) async {
    t.view.physicalSize = const Size(860, 3000);
    t.view.devicePixelRatio = 2;
    await t.pumpWidget(_app(w));
    await t.pumpAndSettle();
  }

  testWidgets('الكشف: الجدول من الخادم بالترويسة والرموز، وزرّا PDF وExcel، والشهر بلا مستقبل', (t) async {
    await pump(t, const ReportTableScreen(reportKey: 'student-attendance', title: 'حضور الطلاب'));
    expect(find.text('كشف حضور الطلاب'), findsOneWidget);
    expect(find.text('آمال حمدي محارب'), findsOneWidget);
    expect(find.text('6\nالجمعة'), findsOneWidget);
    expect(find.text('تنزيل PDF'), findsOneWidget);
    expect(find.text('إرسال PDF'), findsOneWidget);
    expect(find.text('تنزيل Excel'), findsOneWidget);
    final next = t.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.chevron_left));
    expect(next.onPressed, isNull);
  });

  testWidgets('الطلبات: القائمة بحالاتها، وتفاصيل المُعادة بملاحظة الإدارة وسجلها وتعديلها', (t) async {
    await pump(t, const RequestsScreen());
    expect(find.text('قيد الاعتماد'), findsOneWidget);
    expect(find.text('أُعيدت للتعديل'), findsOneWidget);
    expect(find.text('طلبية جديدة'), findsOneWidget);
    await pump(t, const RequestDetailScreen(id: 'r2'));
    expect(find.text('ملاحظة الإدارة: حدّد المقاس المطلوب'), findsOneWidget);
    expect(find.textContaining('أُعيدت لصاحب الطلب للتعديل'), findsOneWidget);
    expect(find.text('تعديل وإعادة التقديم'), findsOneWidget);
    expect(find.text('إلغاء الطلبية'), findsOneWidget);
  });
}
