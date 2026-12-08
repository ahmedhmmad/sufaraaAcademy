// شاشتا الرئيسية والطلاب بتصميم Figma الثاني (D158): قواعد الويب D151 وD153 وD157 في التطبيق
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/core/providers.dart';
import 'package:sufaraa_app/features/home/home_screen.dart';
import 'package:sufaraa_app/features/students/students_screen.dart';
import 'package:sufaraa_app/theme/brand.dart';

final _me = {'profile': {'full_name': 'إسلام جهاد عيسى عمر', 'gender': 'm'}, 'memberships': []};
Map<String, dynamic> _day(bool ack, {bool noCircleToday = false}) => {
      'date': '2026-11-23', 'today': '2026-11-23', 'locked': false,
      'attendance': ack ? {'status': 'present', 'entered_at': '2026-11-23T06:03:00Z'} : null,
      'work_enabled': ack,
      'circles': noCircleToday ? [] : [{'id': 'c1', 'name': 'حلقة أم الدرداء', 'type': 'hifz'}],
    };
final _home = {
  'home': {'date': '2026-11-23', 'enrolled': 22, 'active_today': 9, 'new_quarters': 43, 'review_quarters': 3,
           'circles': [{'id': 'c1', 'name': 'حلقة أم الدرداء', 'type': 'hifz', 'center': 'مركز أم الدرداء', 'today': true}]},
  'utc_offset_min': 120,
  'next_session': {'in_days': 0, 'date': '2026-11-23', 'time': '16:00'},
  'active_month': 19,
  'plan': {'done': 136, 'target': 200},
  'review': [{'student_id': 's3', 'name': 'آية أحمد محمود جندية'}],
  'summaries': [{'circle': 'حلقة أم الدرداء', 'type': 'hifz', 'circle_gender': 'f', 'center': 'مركز أم الدرداء', 'enrolled': 22, 'present': 18, 'new_quarters': 43, 'review_quarters': 3, 'reading_quarters': 0, 'activities': [], 'honors': []}],
};
final _students = [
  {'student_id': 's1', 'name': 'آلاء الطناني', 'circle_id': 'c1', 'circle': 'حلقة أم الدرداء', 'circle_type': 'hifz', 'current_juz': 1, 'month_new_quarters': 12, 'active_month': true, 'plan_quarters': 20, 'done_quarters': 15, 'alert': null,
   'guardian': {'enabled': true, 'has_phone': true, 'last': null}},
  {'student_id': 's2', 'name': 'آمال حمدي محارب', 'circle_id': 'c1', 'circle': 'حلقة أم الدرداء', 'circle_type': 'hifz', 'current_juz': 2, 'month_new_quarters': 0, 'active_month': false, 'plan_quarters': 20, 'done_quarters': 4, 'alert': 'behind',
   'guardian': {'enabled': false, 'has_phone': true, 'last': null}},
  {'student_id': 's3', 'name': 'آية أحمد محمود', 'circle_id': 'c1', 'circle': 'حلقة أم الدرداء', 'circle_type': 'hifz', 'current_juz': 3, 'month_new_quarters': 8, 'active_month': true, 'plan_quarters': null, 'done_quarters': null, 'alert': null,
   'guardian': {'enabled': true, 'has_phone': true, 'last': {'status': 'pending'}}},
];

Widget _app(Widget child, {bool ack = false, bool noCircleToday = false}) => ProviderScope(
      overrides: [
        meProvider.overrideWith((ref) async => _me),
        teacherDayProvider.overrideWith((ref) async => _day(ack, noCircleToday: noCircleToday)),
        appHomeProvider.overrideWith((ref) async => _home),
        appStudentsProvider.overrideWith((ref) async => _students),
        unreadNotificationsProvider.overrideWith((ref) async => 2),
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
  testWidgets('قبل الإقرار: «سجّل حضورك» و«بدء الحلقة» مقفل', (t) async {
    t.view.physicalSize = const Size(860, 4800);
    t.view.devicePixelRatio = 2;
    await t.pumpWidget(_app(const HomeScreen()));
    await t.pumpAndSettle();
    expect(find.text('أهلاً بك، أستاذ إسلام عمر'), findsOneWidget);
    expect(find.text('سجّل حضورك'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
    expect(find.text('سجّل حضورك أولاً ليُفعَّل'), findsOneWidget);
    expect(find.text('68%'), findsOneWidget);
    expect(find.text('اليوم، 4:00 مساءً'), findsOneWidget);
  });

  testWidgets('بعد الإقرار: وقت الحضور بتوقيت المركز و«بدء الحلقة» مفعّل', (t) async {
    t.view.physicalSize = const Size(860, 4800);
    t.view.devicePixelRatio = 2;
    await t.pumpWidget(_app(const HomeScreen(), ack: true));
    await t.pumpAndSettle();
    expect(find.text('سُجّل حضورك الساعة 08:03'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'بدء الحلقة الآن'), findsOneWidget);
  });

  // معلم الحلقة الواحدة: إن لم تنعقد حلقته اليوم (أو لم يُقرّ بعد) كان زر «بدء الحلقة» مقفلاً، وهو الطريق الوحيد
  // إلى شاشة اليوم حيث اختيار التاريخ، فلا يستطيع رصد يوم سابق. «اختيار يوم آخر» متاح دائماً
  for (final (ack, none) in [(false, false), (true, true), (false, true)]) {
    testWidgets('«اختيار يوم آخر» متاح (إقرار: $ack، بلا حلقة اليوم: $none)', (t) async {
      t.view.physicalSize = const Size(860, 4800);
      t.view.devicePixelRatio = 2;
      await t.pumpWidget(_app(const HomeScreen(), ack: ack, noCircleToday: none));
      await t.pumpAndSettle();
      final btn = find.ancestor(of: find.text('اختيار يوم آخر'), matching: find.byWidgetPredicate((w) => w is TextButton));
      expect(btn, findsOneWidget);
      expect(t.widget<TextButton>(btn).onPressed, isNotNull);
    });
  }

  testWidgets('الطلاب: المرشحات وحالة زر ولي الأمر', (t) async {
    t.view.physicalSize = const Size(860, 2600);
    t.view.devicePixelRatio = 2;
    await t.pumpWidget(_app(const StudentsScreen()));
    await t.pumpAndSettle();
    expect(find.text('يحتاج مراجعة 1'), findsOneWidget);
    expect(find.text('موقوف في الإعدادات'), findsOneWidget);
    // تبويب الطلاب يرسل الإنجاز اليومي (D185)، فلا حالة «آخر إرسال» للشهري فيه
    expect(find.text('سيُرسل خلال دقائق'), findsNothing);
    await t.tap(find.text('يحتاج مراجعة 1'));
    await t.pumpAndSettle();
    expect(find.text('آمال حمدي محارب'), findsOneWidget);
    expect(find.text('آلاء الطناني'), findsNothing);
  });
}
