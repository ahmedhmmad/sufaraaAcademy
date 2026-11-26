// D186 (spec/79): افتتاح المعلم حلقة تحفيظ، وإضافة طالب مسجَّل سابقاً بالهوية
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/core/open_circle.dart';
import 'package:sufaraa_app/features/circles/open_circle_screen.dart';
import 'package:sufaraa_app/features/students/existing_student_enroll.dart';
import 'package:sufaraa_app/features/students/student_form_screen.dart';
import 'package:sufaraa_app/theme/brand.dart';

({Map<String, dynamic>? args, List<String> fields}) _args({
  String? center = 'c1',
  String name = '  حلقة الفجر ',
  String capacity = '',
  List<String> programs = const ['hifz', 'hifz', 'tathbeet'],
  List<int> weekdays = const [5, 1, 3, 1],
  String link = '',
}) =>
    openCircleArgs(
      center: center,
      program: '',
      name: name,
      gender: 'm',
      level: ' ',
      capacity: capacity,
      programs: programs,
      weekdays: weekdays,
      deliveryMode: 'in_person',
      location: ' المسجد ',
      meetingLink: link,
      opId: 'op',
    );

Widget _app(Widget child) => ProviderScope(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(scaffoldBackgroundColor: Brand.paper, colorScheme: ColorScheme.fromSeed(seedColor: Brand.navy)),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
        home: Scaffold(body: child),
      ),
    );

void main() {
  group('openCircleArgs', () {
    test('يطبّع القيم كالويب: بلا مسافات، والبرامج والأيام بلا تكرار والأيام مرتبة', () {
      final r = _args();
      expect(r.fields, isEmpty);
      expect(r.args, {
        'p_center': 'c1', 'p_name': 'حلقة الفجر', 'p_program': null, 'p_gender': 'm', 'p_level': null, 'p_capacity': null,
        'p_programs': ['hifz', 'tathbeet'], 'p_weekdays': [1, 3, 5], 'p_delivery_mode': 'in_person', 'p_location': 'المسجد',
        'p_meeting_link': null, 'p_client_op_id': 'op',
      });
    });

    test('يرفض الناقص والخاطئ بأسماء الحقول', () {
      final r = _args(center: null, name: 'ح', capacity: '0', programs: const [], weekdays: const [0], link: 'meet');
      expect(r.args, isNull);
      expect(r.fields, ['المركز', 'اسم الحلقة', 'السعة', 'برامج الحلقة', 'أيام الحلقة', 'رابط اللقاء']);
    });

    test('السعة بين 1 و500', () {
      expect(_args(capacity: '501').args, isNull);
      expect(_args(capacity: '25').args?['p_capacity'], 25);
    });
  });

  Future<void> pump(WidgetTester t, Widget w) async {
    t.view.physicalSize = const Size(860, 3600);
    t.view.devicePixelRatio = 2;
    await t.pumpWidget(_app(w));
    await t.pumpAndSettle();
  }

  testWidgets('نموذج الافتتاح: الحقول كاملة، والتحقق قبل الإرسال', (t) async {
    await pump(
      t,
      const OpenCircleForm(
        centers: [
          {'id': 'ce1', 'name': 'مركز أم الدرداء', 'programs': []},
        ],
        hifzPrograms: [
          {'code': 'hifz', 'name': 'تحفيظ'},
          {'code': 'tathbeet', 'name': 'تثبيت'},
        ],
      ),
    );
    for (final l in ['المركز', 'اسم الحلقة', 'الجنس', 'المستوى', 'السعة القصوى', 'برامج الحلقة', 'طريقة الانعقاد', 'المكان']) {
      expect(find.text(l), findsOneWidget, reason: l);
    }
    expect(find.text('مركز أم الدرداء'), findsOneWidget);
    expect(find.text('أيام انعقاد الحلقة (0)'), findsOneWidget);
    expect(find.text('السبت'), findsOneWidget);
    expect(find.text('رابط اللقاء'), findsNothing); // الوجاهي بلا رابط
    await t.tap(find.text('افتتاح الحلقة'));
    await t.pumpAndSettle();
    expect(find.text('أكمل أو صحّح: اسم الحلقة'), findsOneWidget);
  });

  testWidgets('طالب مسجَّل سابقاً: الحلقة ورقم الهوية وزر البحث', (t) async {
    await pump(
      t,
      const ExistingStudentEnroll(
        circles: [
          {'id': 'c1', 'name': 'حلقة الفجر', 'type': 'hifz', 'programs': ['hifz']},
          {'id': 'c2', 'name': 'حلقة العصر', 'type': 'hifz', 'programs': ['hifz']},
        ],
        hifzPrograms: [
          {'code': 'hifz', 'name': 'تحفيظ'},
        ],
      ),
    );
    expect(find.text('الحلقة'), findsOneWidget);
    expect(find.text('رقم هوية الطالب'), findsOneWidget);
    expect(find.text('بحث'), findsOneWidget);
  });

  testWidgets('إضافة طالب: «طالب جديد» افتراضياً، و«طالب مسجَّل سابقاً» يفتح البحث بالهوية', (t) async {
    t.view.physicalSize = const Size(860, 5200);
    t.view.devicePixelRatio = 2;
    await t.pumpWidget(ProviderScope(
      overrides: [
        formOptionsProvider.overrideWith((ref) async => {
              'circles': [{'id': 'c1', 'name': 'حلقة الفجر', 'type': 'hifz', 'center': 'ce1', 'programs': ['hifz']}],
              'hifz_programs': [{'code': 'hifz', 'name': 'تحفيظ', 'measure': 'quran'}],
              'course_programs': [],
            }),
        openCircleOptionsProvider.overrideWith((ref) async => const []),
      ],
      child: const MaterialApp(
        locale: Locale('ar'),
        supportedLocales: [Locale('ar')],
        localizationsDelegates: [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
        home: StudentFormScreen(),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.text('طالب جديد'), findsOneWidget);
    expect(find.text('اسم الطالب :'), findsOneWidget);
    await t.tap(find.text('طالب مسجَّل سابقاً'));
    await t.pumpAndSettle();
    expect(find.text('رقم هوية الطالب'), findsOneWidget);
    expect(find.text('اسم الطالب :'), findsNothing);
  });

  testWidgets('إضافة طالب بلا حلقة: دعوة لافتتاح حلقة لمن له الصلاحية', (t) async {
    await t.pumpWidget(ProviderScope(
      overrides: [
        formOptionsProvider.overrideWith((ref) async => {'circles': [], 'hifz_programs': [], 'course_programs': []}),
        openCircleOptionsProvider.overrideWith((ref) async => [{'id': 'ce1', 'name': 'مركز', 'programs': []}]),
      ],
      child: const MaterialApp(
        locale: Locale('ar'),
        supportedLocales: [Locale('ar')],
        localizationsDelegates: [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
        home: StudentFormScreen(),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.text('ليست لك حلقة بعد. افتتح حلقة تحفيظ ثم أضف طلابها.'), findsOneWidget);
    expect(find.text('افتتاح حلقة تحفيظ'), findsOneWidget);
  });
}
