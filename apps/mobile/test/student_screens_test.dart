// شاشات م-ب (D158): تسجيل الحفظ بالتصميم الجديد، وصفحة الطالب ببطاقاتها، ونموذجه
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/core/offline_actions.dart';
import 'package:sufaraa_app/core/providers.dart';
import 'package:sufaraa_app/core/quran.dart';
import 'package:sufaraa_app/features/students/student_form_screen.dart';
import 'package:sufaraa_app/features/students/student_screen.dart';
import 'package:sufaraa_app/features/today/circle_screen.dart';
import 'package:sufaraa_app/features/today/work_screen.dart';
import 'package:sufaraa_app/theme/brand.dart';

final _circleDay = {
  'circle': {'id': 'c1', 'name': 'حلقة أم الدرداء', 'type': 'hifz'},
  'date': '2026-11-23',
  'students': [
    {'student_id': 's1', 'name': 'آلاء الطناني', 'program_info': {'measure': 'quran'}, 'progress': {'current_juz': 1, 'quarters_in_current_juz': 53, 'juz_limit_quarters': 80},
     'attendance': null, 'work': [], 'open_assignments': []},
    {'student_id': 's2', 'name': 'آمال حمدي', 'program_info': {'measure': 'quran'}, 'attendance': null, 'work': [], 'open_assignments': []},
  ],
};
final _student = {
  'student': {'id': 's1', 'name': 'آلاء الطناني', 'gender': 'f', 'username': 'alaa.t', 'center': 'مركز أم الدرداء'},
  'details': {'whatsapp': '+970599123456', 'guardian_phone_last4': '4411', 'month_plan': 80, 'plan_done': 48, 'national_id': '••••5521', 'birth_set': true, 'delivery_mode': 'in_person', 'memorized_juz': 2, 'ahkam_courses': ['qualifying']},
  'progress': {'progress': {'current_juz': 3, 'total_new_quarters': 168}},
  'attendance': {'present': 18, 'late': 1, 'absent': 2, 'excused': 0},
  'month_new_quarters': 48,
  'enrollments': [{'id': 'e1', 'circle_id': 'c1', 'circle': 'حلقة أم الدرداء', 'type': 'hifz', 'program': 'hifz', 'program_name': 'تحفيظ', 'start_date': '2026-09-01'}],
  'rank': {'rank': 2, 'total': 22},
  'guardian': {'enabled': true, 'has_phone': true, 'last': null},
  'exams': {'count': 1, 'last': {'title': 'اختبار الجزء الثاني', 'grade': 'ممتاز'}},
  'transfers': [],
  'plan': {'start_juz': 1, 'direction': 'asc', 'locked': false},
};
final _opts = {
  'circles': [{'id': 'c1', 'name': 'حلقة أم الدرداء', 'type': 'hifz', 'center': 'ce1', 'programs': ['hifz']}],
  'hifz_programs': [{'code': 'hifz', 'name': 'تحفيظ', 'measure': 'quran'}, {'code': 'arabic_reading', 'name': 'قراءة عربية', 'measure': 'book'}],
  'course_programs': [],
};

class _FakeActions extends OfflineActions {
  _FakeActions(super.ref, this.calls);
  final List<String> calls;
  @override
  Future<void> setEnrollmentState({
    required String circleId,
    required String enrollmentId,
    required String state,
    String? pauseReason,
    String? expectedReturn,
    required String reason,
  }) async =>
      calls.add('$enrollmentId:$state');
}

Widget _app(Widget child, {Map<String, dynamic>? day}) => ProviderScope(
      overrides: [
        circleDayProvider('c1').overrideWith((ref) async => day ?? _circleDay),
        appStudentProvider('s1').overrideWith((ref) async => _student),
        formOptionsProvider.overrideWith((ref) async => _opts),
        selectedYmdProvider.overrideWithValue('2026-11-23'),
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
  setUpAll(Quran.load);

  Future<void> pump(WidgetTester t, Widget w, {Map<String, dynamic>? day}) async {
    t.view.physicalSize = const Size(860, 5200);
    t.view.devicePixelRatio = 2;
    await t.pumpWidget(_app(w, day: day));
    await t.pumpAndSettle();
  }

  testWidgets('تسجيل الحفظ: الحضور حاضر افتراضياً، وأزرار المقدار تملأ الحقل، والواجب مطوي، والسجل تبويب', (t) async {
    await pump(t, const WorkScreen(circleId: 'c1', studentId: 's1'));
    expect(find.text('الحفظ الجديد'), findsOneWidget);
    expect(find.text('المراجعة'), findsOneWidget);
    expect(find.text('حاضر'), findsOneWidget);
    // D185: حالتان فقط، وبلا أزرار مقدار (الكتابة في الحقل)
    expect(find.text('متأخر'), findsNothing);
    expect(find.text('معذور'), findsNothing);
    for (final b in ['ربع صفحة', 'صفحة ونصف', 'صفحة', 'صفحتان', '3 صفحات']) {
      expect(find.text(b), findsNothing, reason: b);
    }
    expect(find.text('ما يحفظه الطالب للقاء القادم'), findsOneWidget);
    expect(find.text('عدد الصفحات (مثل 0.5 أو 1)'), findsNWidgets(2));
    await t.tap(find.text('الواجب'));
    await t.pumpAndSettle();
    expect(find.text('عدد الصفحات (مثل 0.5 أو 1)'), findsNWidgets(3));
    expect(find.text('حفظ والانتقال للتالي'), findsOneWidget);
  });

  testWidgets('ما رُصد اليوم: زر تعديل العمل بجانب سلة الحذف، ويفتح نموذجاً معبّأً', (t) async {
    final students = (_circleDay['students'] as List).cast<Map<String, dynamic>>();
    final s1 = {
      ...students.first,
      'work': [
        {'id': 'w1', 'student_id': 's1', 'kind': 'review', 'quarters': 8, 'start_idx': 8, 'end_idx': 20, 'version': 2, 'work_date': '2026-11-23', 'note': 'جيد'},
      ],
    };
    await pump(t, const WorkScreen(circleId: 'c1', studentId: 's1'), day: {..._circleDay, 'students': [s1, students[1]]});
    final edit = find.byTooltip('تعديل العمل');
    final del = find.byTooltip('إلغاء العمل');
    expect(edit, findsOneWidget);
    expect(del, findsOneWidget);
    expect((t.getCenter(edit).dy - t.getCenter(del).dy).abs(), lessThan(1), reason: 'في الصف نفسه');
    await t.tap(edit);
    await t.pumpAndSettle();
    expect(find.text('تعديل العمل المرصود'), findsOneWidget);
    expect(find.text('حفظ التعديل'), findsOneWidget);
    expect(find.widgetWithText(TextField, '2'), findsOneWidget, reason: 'المقدار بالصفحات');
    expect(find.widgetWithText(TextField, 'جيد'), findsOneWidget, reason: 'الملاحظة');
  });

  testWidgets('صفحة الطالب: البطاقات وزرّا النقل والتعديل وزر ولي الأمر', (t) async {
    await pump(t, const StudentScreen(studentId: 's1'));
    for (final x in ['نقل الطالب', 'تعديل', 'البيانات والحساب', 'إنجاز الطالب', 'الحضور', 'الاختبارات', 'ترتيبه في الحلقة', 'إرسال التقرير الشهري']) {
      expect(find.text(x), findsWidgets, reason: x);
    }
    expect(find.text('12 من 20 صفحة · 60%'), findsOneWidget);
    expect(find.text('00970599123456'), findsOneWidget);
    expect(find.text('••••4411'), findsOneWidget);
    expect(find.text('90%'), findsNWidgets(2));
  });

  testWidgets('النموذج: اتجاه الحفظ لبرنامج المصحف ويختفي لبرنامج الكتاب', (t) async {
    await pump(t, const StudentFormScreen(studentId: 's1'));
    expect(find.text('اتجاه الحفظ :'), findsOneWidget);
    expect(find.text('اسم الدخول :'), findsOneWidget);
    await t.tap(find.text('تحفيظ'));
    await t.pumpAndSettle();
    await t.tap(find.text('قراءة عربية').last);
    await t.pumpAndSettle();
    expect(find.text('اتجاه الحفظ :'), findsNothing);
  });

  // تعديل D244 (مراجعة 2): الرصد الأسبوعي يمنع المتوقف والمنقطع كاليومي
  final weekDay = {
    ..._circleDay,
    'recording_mode': 'weekly',
    'week': {'start': '2026-11-17', 'end': '2026-11-23', 'scheduled_days': 5, 'last_week_end': null},
    'students': [
      (_circleDay['students'] as List)[0],
      {...((_circleDay['students'] as List)[1] as Map<String, dynamic>), 'attendance_state': 'paused', 'pause_reason': 'intermittent'},
    ],
  };

  testWidgets('الأسبوعي: لا تسجيل ولا رصد للمتوقف في شاشة الحلقة', (t) async {
    await pump(t, const CircleScreen(circleId: 'c1'), day: weekDay);
    expect(find.text('رصد إنجاز الأسبوع'), findsOneWidget);
    expect(find.text('غيّر الحالة إلى «مسجّل» لتسجيل حضوره ورصده'), findsOneWidget);
  });

  // قرار المالك 2026-12-08 (تعديل D244): «حاضر» للمتقطّع يسأل «إعادته إلى مسجّل؟»، فتُطابَق الحالة قبل الحضور
  Map<String, dynamic> dayWith(String state, String? reason) => {
        ..._circleDay,
        'students': [
          (_circleDay['students'] as List)[0],
          {...((_circleDay['students'] as List)[1] as Map<String, dynamic>), 'enrollment_id': 'e2', 'attendance_state': state, 'pause_reason': reason},
        ],
      };

  testWidgets('المتقطّع: «حاضر» يسأل ثم يعيده مسجّلاً قبل الحضور', (t) async {
    final fake = <String>[];
    t.view.physicalSize = const Size(860, 5200);
    t.view.devicePixelRatio = 2;
    await t.pumpWidget(ProviderScope(
      overrides: [
        circleDayProvider('c1').overrideWith((ref) async => dayWith('paused', 'intermittent')),
        selectedYmdProvider.overrideWithValue('2026-11-23'),
        offlineActionsProvider.overrideWith((ref) => _FakeActions(ref, fake)),
      ],
      child: MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
        home: const CircleScreen(circleId: 'c1'),
      ),
    ));
    await t.pumpAndSettle();
    await t.tap(find.text('حاضر').last);
    await t.pumpAndSettle();
    expect(find.text('إعادته إلى «مسجّل»؟'), findsOneWidget);
    await t.tap(find.text('نعم، أعده مسجّلاً'));
    await t.pumpAndSettle();
    expect(fake, ['e2:regular']);
  });

  testWidgets('المتوقف إجازةً: «حاضر» معطّل بلا سؤال', (t) async {
    await pump(t, const CircleScreen(circleId: 'c1'), day: dayWith('paused', 'temporary'));
    await t.tap(find.text('حاضر').last);
    await t.pumpAndSettle();
    expect(find.text('إعادته إلى «مسجّل»؟'), findsNothing);
  });

  testWidgets('الأسبوعي: شاشة الرصد بلا حفظ للمتوقف', (t) async {
    await pump(t, const WorkScreen(circleId: 'c1', studentId: 's2'), day: weekDay);
    expect(find.text('حفظ والانتقال للتالي'), findsNothing);
    expect(find.text('غيّر الحالة إلى «مسجّل» لتسجيل حضوره ورصده'), findsOneWidget);
  });
}
