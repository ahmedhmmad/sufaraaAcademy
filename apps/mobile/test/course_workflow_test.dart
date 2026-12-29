// D296 (spec/130): سير عمل الدورة في التطبيق، وترتيب السور بحسب الاتجاه، وفتح «بياناتي» عند منع التقرير.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:sufaraa_app/core/course_exam.dart';
import 'package:sufaraa_app/core/course_request.dart';
import 'package:sufaraa_app/core/course_week.dart';
import 'package:sufaraa_app/core/offline_actions.dart';
import 'package:sufaraa_app/core/providers.dart';
import 'package:sufaraa_app/core/quran.dart';
import 'package:sufaraa_app/core/sync.dart';
import 'package:sufaraa_app/data/api.dart';
import 'package:sufaraa_app/data/local_views.dart';
import 'package:sufaraa_app/data/outbox_op.dart';
import 'package:sufaraa_app/features/courses/course_requests_screen.dart';
import 'package:sufaraa_app/features/exams/course_exam_screens.dart';
import 'package:sufaraa_app/features/messages/notifications_screen.dart';
import 'package:sufaraa_app/features/students/course_students.dart';
import 'package:sufaraa_app/features/students/student_form_screen.dart';
import 'package:sufaraa_app/features/students/student_screen.dart' show appStudentProvider;
import 'package:sufaraa_app/features/today/course_week_form.dart';
import 'package:sufaraa_app/features/today/work_screen.dart';

import 'local_views_test.dart' as lv;

Map<String, dynamic> _snapshot(DateTime gen, {List<Map<String, dynamic>> weeks = const [], Map<String, dynamic>? info, bool past = false}) {
  final s = lv.snapshot(gen);
  s['can_record_past_day'] = past;
  final c = (s['circles'] as List).single as Map<String, dynamic>;
  c['type'] = 'course';
  c['recording_mode'] = 'weekly';
  c['weekly_attendance'] = weeks;
  c['course_week'] = info ?? {'has_surah': true, 'next_due': null, 'sessions_default': 2, 'last_surah': null, 'records': []};
  return s;
}

Map<String, dynamic> _course(LocalViews v, String date, DateTime now) => ((v.circleDay(lv.circle, date, now)['week'] as Map)['course'] as Map).cast<String, dynamic>();

OutboxOp _weekOp(String end, {String status = 'pending', Map<String, dynamic>? result, int? base, int? surah = 5}) {
  final o = lv.op(
    OutboxOp.courseWeek,
    {
      'p_circle': lv.circle,
      'p_week_end': end,
      'p_lessons': 'أحكام النون',
      'p_surah': surah,
      'p_sessions': 3,
      'p_base_version': base,
      'p_items': [
        {'student_id': lv.s1, 'days_present': 2, 'days_absent': 1, 'note': 'تحسّن'},
      ],
    },
    circleId: lv.circle,
    date: end,
    status: status,
  );
  return result == null
      ? o
      : OutboxOp(seq: o.seq, opId: o.opId, opType: o.opType, payload: o.payload, status: status, createdAt: o.createdAt, circleId: o.circleId, workDate: o.workDate, result: result);
}

class _Actions extends Fake implements OfflineActions {
  final saved = <Map<String, dynamic>>[];
  @override
  Future<void> saveCourseWeek({
    required String circleId,
    required String weekEnd,
    required String lessons,
    required int? surah,
    required int sessions,
    required List<({String studentId, int present, int absent, String? note})> items,
  }) async =>
      saved.add({'end': weekEnd, 'lessons': lessons, 'surah': surah, 'sessions': sessions, 'items': items});
}

class _Api extends Fake implements TeacherApi {
  final joins = <List<String>>[];
  final queries = <String>[];
  @override
  Future<Map<String, dynamic>> courseCenterStudents(String circleId, String query) async {
    queries.add(query);
    return {
      'items': [
        {'id': 'a', 'full_name': 'أحمد سالم', 'gender': 'm', 'current_circle': circleId == 'h1' ? 'حلقة العصر' : null},
        {'id': 'b', 'full_name': 'بلال عمر', 'gender': 'm'},
      ],
      'more': true,
    };
  }

  final enrolls = <List<String?>>[];
  final transfers = <List<String?>>[];

  @override
  Future<Object?> enrollStudent(String studentId, String circleId, String? program) async {
    enrolls.add([studentId, circleId, program]);
    return null;
  }

  @override
  Future<Map<String, dynamic>> findStudent(String circleId, String nationalId) async => nationalId == '900000001'
      ? {'found': true, 'student': {'id': 'c', 'full_name': 'زيد علي', 'current_circle': null}}
      : {'found': false, 'reason': 'other_center_transfer', 'transfer': {'id': 'd', 'full_name': 'عمر خالد', 'center': 'مركز الهدى'}};

  @override
  Future<Object?> requestHifzTransferIn(String circleId, String studentId, String? program, String reason) async {
    transfers.add([circleId, studentId, program, reason]);
    return null;
  }

  @override
  Future<List<Map<String, dynamic>>> myTransferRequests() async => const [];

  @override
  Future<Object?> requestCourseJoin(String circleId, String studentId, String reason) async {
    joins.add([circleId, studentId, reason]);
    return null;
  }
}

/// بلا مزامنة ولا مؤقتات في اختبارات الشاشات
class _NoSync extends SyncController {
  @override
  SyncState build() => const SyncState();

  @override
  Future<void> syncNow({bool force = false, bool quiet = false}) async {}
}

Widget _app(Widget child, {OfflineActions? actions, TeacherApi? api}) => ProviderScope(
      overrides: [
        if (actions != null) offlineActionsProvider.overrideWithValue(actions),
        if (api != null) apiProvider.overrideWithValue(api),
      ],
      child: MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
        home: Scaffold(body: child),
      ),
    );

void _phone(WidgetTester t, {double height = 1800}) {
  t.view.physicalSize = Size(390, height);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(Quran.load);
  final gen = DateTime(2026, 11, 20, 8);
  final now = DateTime(2026, 11, 20, 10);

  group('ترتيب السور', () {
    test('«تصاعدي» من الناس إلى الفاتحة، وغيره من الفاتحة إلى الناس', () {
      final q = Quran.instance;
      expect([q.surahsFor('desc').first.number, q.surahsFor('desc').last.number], [114, 1]);
      expect([q.surahsFor('asc').first.number, q.surahsFor(null).first.number], [1, 1]);
      expect(q.surahs.first.number, 1); // الأصل لا ينقلب، فالوصول برقم السورة سليم
    });

    testWidgets('نموذج التعديل يعرضها باتجاه الطالب', (t) async {
      final q = Quran.instance;
      await t.pumpWidget(_app(EditWorkDialog(w: {'id': 'w', 'kind': 'review', 'quarters': 4, 'start_idx': q.index(2, 1), 'end_idx': q.index(2, 5)}, direction: 'desc')));
      final drop = t.widgetList<DropdownButton<int>>(find.byType(DropdownButton<int>)).first;
      expect(drop.items!.first.value, 114);
    });
  });

  test('منع PDF بسبب البيانات يصل بسببه، فتُفتح شاشة «بياناتي»', () {
    final e = TeacherApi.parseRouteError(http.Response.bytes(
        utf8.encode(jsonEncode({'code': 'forbidden', 'message_ar': 'حدّث بياناتك', 'details': {'reason': 'teacher_profile_pending'}})), 403));
    expect([e.code, e.reason, e.message], ['forbidden', 'teacher_profile_pending', 'حدّث بياناتك']);
    expect(TeacherApi.parseRouteError(http.Response('<html>', 401)).code, 'unauthenticated');
  });

  test('إشعار طلب الدورة يفتح الطلب', () {
    const id = '051bf42e-a159-4f35-834a-47fc55985c21';
    expect(notificationRoute('/course-requests/$id'), '/course-requests/$id');
    expect(notificationRoute('/course-requests'), '/course-requests');
  });

  group('حساب الأسبوع', () {
    test('حاضر وغائب وجزئي ذهاباً وإياباً', () {
      expect(countsOf((status: 'present', attended: 0), 3), (present: 3, absent: 0));
      expect(countsOf((status: 'absent', attended: 0), 3), (present: 0, absent: 3));
      expect(countsOf((status: 'partial', attended: 1), 3), (present: 1, absent: 2));
      expect(markOf({'days_present': 1, 'days_absent': 2}), (status: 'partial', attended: 1));
      expect(markOf(null), isNull);
    });
    test('الجزئي لا يصلح إن قل عدد اللقاءات، والعدد من 1 إلى 7', () {
      expect(countsOf((status: 'partial', attended: 2), 2), isNull);
      expect(countsOf((status: 'present', attended: 0), 8), isNull);
      expect(countsOf(null, 2), isNull);
    });
    test('أول خطأ في الحفظ', () {
      expect(courseWeekError(lessons: ' ', sessions: 2, remaining: const []), contains('الدروس'));
      expect(courseWeekError(lessons: 'x', sessions: null, remaining: const []), contains('من 1 إلى 7'));
      expect(courseWeekError(lessons: 'x', sessions: 2, remaining: const ['أ', 'ب', 'ج', 'د']), 'حدّد حضور: أ، ب، ج و1 غيرهم');
      expect(courseWeekError(lessons: 'x', sessions: 2, remaining: const []), isNull);
    });
  });

  group('أسبوع الدورة دون اتصال', () {
    test('أول أسبوع ينتهي اليوم ومفتوح', () {
      final w = _course(LocalViews(_snapshot(gen), const []), '2026-11-20', now);
      expect([w['end'], w['open'], w['can_edit'], w['recorded'], w['sessions_default']], ['2026-11-20', true, true, false, 2]);
    });

    test('قبل موعد التالي: يُعرض آخر أسبوع للتعديل بسجله', () {
      final v = LocalViews(
        _snapshot(gen, weeks: [
          {'student_id': lv.s1, 'week_end': '2026-11-17', 'days_present': 1, 'days_absent': 1, 'note': 'ن', 'version': 4},
        ], info: {
          'has_surah': true,
          'next_due': '2026-11-24',
          'sessions_default': 2,
          'last_surah': {'surah': 7, 'week_end': '2026-11-17'},
          'records': [
            {'week_end': '2026-11-10', 'lessons': 'أول', 'current_surah': 6, 'sessions_count': 2, 'version': 1},
            {'week_end': '2026-11-17', 'lessons': 'ثان', 'current_surah': 7, 'sessions_count': 2, 'version': 3},
          ],
        }),
        const [],
      );
      final w = _course(v, '2026-11-20', now);
      expect([w['end'], w['recorded'], w['can_edit'], w['open'], w['previous_surah']], ['2026-11-17', true, true, true, 6]);
      expect((w['record'] as Map)['lessons'], 'ثان');
      expect(v.courseWeekVersion(lv.circle, '2026-11-17'), 3);
      final d = v.circleDay(lv.circle, '2026-11-20', now);
      expect(((d['students'] as List).cast<Map>().firstWhere((s) => s['student_id'] == lv.s1)['weekly'] as Map)['note'], 'ن');
      // الطالب الذي التحق بعد نهاية الأسبوع ليس في كشفه (الخادم يرفضه)
      expect((d['students'] as List).cast<Map>().any((s) => s['student_id'] == lv.s2), false);
    });

    test('موعد الخادم من الحضور اليومي السابق يؤخر أول أسبوع', () {
      final v = LocalViews(_snapshot(gen, info: {'has_surah': false, 'next_due': '2026-11-23', 'sessions_default': 1, 'records': []}), const []);
      expect(_course(v, '2026-11-20', now)['open'], false);
      expect(v.weeklyDue(now).single['due'], false);
    });

    test('المعلّق يظهر فوراً بسورته وحضوره وموعده', () {
      final v = LocalViews(_snapshot(gen), [_weekOp('2026-11-20')]);
      final w = _course(v, '2026-11-20', now);
      expect([w['recorded'], (w['record'] as Map)['pending'], (w['record'] as Map)['current_surah'], w['next_due']], [true, true, 5, '2026-11-27']);
      expect(v.weeklyDue(now).single['due'], false);
      // الأسبوع التالي يبدأ بسورة السابق
      final next = _course(v, '2026-11-27', DateTime(2026, 11, 27, 9));
      expect([next['end'], next['recorded'], next['previous_surah']], ['2026-11-27', false, 5]);
    });

    test('من له التسجيل المتأخر يفتح أسبوع اليوم الذي اختاره', () {
      final v = LocalViews(_snapshot(gen, past: true, weeks: [
        {'student_id': lv.s1, 'week_end': '2026-11-12', 'days_present': 1, 'days_absent': 0, 'version': 1},
      ]), const []);
      expect(_course(v, '2026-11-10', now)['end'], '2026-11-12');
      expect(_course(v, '2026-11-20', now)['end'], '2026-11-20');
    });

    test('إصدار الحفظ التالي: من الإيصال، وإلا المتوقع', () {
      expect(nextCourseWeekVersion(_weekOp('2026-11-20')), 1);
      expect(nextCourseWeekVersion(_weekOp('2026-11-20', base: 3)), 4);
      expect(nextCourseWeekVersion(_weekOp('2026-11-20', status: 'applied', result: {'row': {'version': 9}})), 9);
    });

    test('حلقة التحفيظ الأسبوعية بلا نموذج الدورة', () {
      final s = _snapshot(gen);
      ((s['circles'] as List).single as Map)['type'] = 'hifz';
      expect((LocalViews(s, const []).circleDay(lv.circle, '2026-11-20', now)['week'] as Map)['course'], isNull);
    });
  });

  testWidgets('نموذج الأسبوع: يطلب الناقص، والجزئي «حضر 1 من 2»، ويحفظ الكل معاً', (t) async {
    _phone(t);
    final actions = _Actions();
    final v = LocalViews(_snapshot(gen), const []);
    final day = v.circleDay(lv.circle, '2026-11-20', now);
    day['students'] = [
      ...(day['students'] as List),
      {'student_id': lv.s2, 'name': 'بلال'},
    ];
    final students = (day['students'] as List).cast<Map<String, dynamic>>();
    var dirty = false;
    await t.pumpWidget(_app(CourseWeekForm(circleId: lv.circle, day: day, students: students, onDirty: (x) => dirty = x), actions: actions));
    await t.pumpAndSettle();
    await t.tap(find.text('حفظ الأسبوع'));
    await t.pump();
    expect(find.textContaining('اكتب الدروس المنجزة'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('week-lessons')), 'أحكام الميم');
    await t.pump();
    expect(dirty, true);
    await t.tap(find.text('الجميع حضور'));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('partial-${lv.s1}')));
    await t.pump();
    expect(find.text('من 2 لقاءات هذا الأسبوع'), findsOneWidget);
    await t.tap(find.text('حفظ الأسبوع'));
    await t.pumpAndSettle();
    expect(actions.saved.single['lessons'], 'أحكام الميم');
    expect(actions.saved.single['sessions'], 2);
    expect(actions.saved.single['items'], [
      (studentId: lv.s1, present: 1, absent: 1, note: null),
      (studentId: lv.s2, present: 2, absent: 0, note: null),
    ]);
    expect(dirty, false);
    expect(t.takeException(), isNull);
  });

  group('طلب فتح دورة', () {
    ({Map<String, dynamic>? args, List<String> fields}) args({String students = '20', String end = '2027-02-01', String to = '18:00', String name = '', String link = '', String? id}) => courseRequestArgs(
        center: 'c', program: 'p', name: name, students: students, startDate: '2027-01-01', endDate: end, weekdays: const [3, 1, 3], startTime: '16:00', endTime: to,
        gender: 'mixed', deliveryMode: 'online', location: ' ', meetingLink: link, opId: 'op', requestId: id);

    test('المعاملات كما في الموقع', () {
      final a = args().args!;
      expect([a['p_expected_students'], a['p_weekdays'], a['p_name'], a['p_location'], a['p_client_op_id'], a['p_id']], [20, [1, 3], null, null, 'op', null]);
      final edit = args(id: 'r').args!;
      expect([edit['p_id'], edit['p_client_op_id']], ['r', null]);
    });
    test('يرفض الخاطئ بأسماء الحقول', () {
      expect(args(students: '501', end: '2026-12-01', to: '16:00', name: 'د', link: 'meet').fields, ['اسم الدورة في المركز', 'عدد الطلاب', 'تاريخ النهاية', 'إلى الساعة', 'رابط اللقاء']);
    });
    test('المراكز الصالحة وسبب المنع', () {
      expect(courseRequestBlock([{'has_supervisor': false, 'programs': [{}]}]), contains('مشرف يعتمد'));
      expect(courseRequestBlock([{'has_supervisor': true, 'programs': []}]), contains('برنامج دورة'));
      expect(courseRequestBlock([{'has_supervisor': true, 'programs': [{}]}]), isNull);
      expect(timeRange('16:00:00', '18:00:00'), 'من 16:00 إلى 18:00');
    });

    testWidgets('المُعاد يُفتح ببياناته ويُرسل بمعرّفه', (t) async {
      _phone(t);
      Map<String, dynamic>? sent;
      await t.pumpWidget(_app(CourseRequestForm(
        centers: const [
          {'id': 'c', 'name': 'مركز', 'has_supervisor': true, 'programs': [{'id': 'p', 'name': 'تجويد', 'gender': null, 'capacity': null, 'delivery_mode': null}]},
        ],
        current: const {
          'id': 'r', 'center_id': 'c', 'program_id': 'p', 'name': 'تجويد 1', 'expected_students': 12, 'start_date': '2027-01-01', 'end_date': '2027-02-01',
          'weekdays': [6, 1], 'start_time': '16:00:00', 'end_time': '18:00:00', 'gender': 'f', 'delivery_mode': 'in_person', 'location': null, 'meeting_link': null,
        },
        submit: (a) async => sent = a,
        onSent: (_) {},
      )));
      await t.tap(find.text('إرسال للاعتماد'));
      await t.pumpAndSettle();
      expect([sent!['p_id'], sent!['p_start_time'], sent!['p_weekdays'], sent!['p_gender']], ['r', '16:00', [1, 6], 'f']);
      expect(t.takeException(), isNull);
    });
  });

  group('اختبار الدورة', () {
    test('البنود: المقترحة 100، والأخطاء، والحمولة', () {
      expect(examItemsTotal(suggestedExamItems), 100);
      expect(examItemsError(suggestedExamItems), isNull);
      expect(examItemsError(const [(label: 'أ', max: '50')]), contains('100'));
      expect(examItemsError(const [(label: 'أ', max: '50'), (label: ' أ ', max: '50')]), contains('لا يتكرر'));
      expect(examItemsError(const [(label: 'أ', max: '0'), (label: 'ب', max: '100')]), contains('أكبر من 0'));
      expect(examItemsPayload(false, suggestedExamItems), isNull);
      expect(examItemsPayload(true, const [(label: ' نظري  عام ', max: '١٠٠')]), [{'label': 'نظري عام', 'max': 100.0}]);
      expect(examItemsOf({'items': [{'label': 'أ', 'max': 40}, {'label': 'ب', 'max': 60.5}]}).items, [(label: 'أ', max: '40'), (label: 'ب', max: '60.5')]);
      expect(examItemsOf({'items': [{'label': 'الدرجة', 'max': 100}]}).split, false);
    });
    test('اللجنة: المبدئي والبحث والأسماء الخارجية', () {
      final staff = [
        {'user_id': 'me', 'name': 'سامي', 'group': 1},
        {'user_id': 't2', 'name': 'رامي', 'group': 1},
        {'user_id': 'x', 'name': 'هاني', 'group': 3, 'centers': 'مركز الفرقان'},
      ];
      expect(defaultCommittee(staff, 'me'), {'me'});
      expect(defaultCommittee(staff, 'other'), {'me', 't2'});
      expect(filterStaff(staff, 'الفرقان', {'me'}).map((s) => s['user_id']), ['me', 'x']);
      expect(parseExternal(' أ  ب \n\nأ ب\r\nج'), ['أ ب', 'ج']);
    });

    testWidgets('دورة واحدة تُختار وحدها، والإنشاء بلجنة المعلم ودرجة من 100', (t) async {
      _phone(t);
      Map<String, dynamic>? sent;
      Map<String, dynamic>? made;
      await t.pumpWidget(_app(CourseExamForm(
        courses: const [{'id': 'c1', 'name': 'دورة التجويد'}],
        myId: 'me',
        loadStaff: (_) async => [{'user_id': 'me', 'name': 'سامي', 'group': 1, 'centers': null}, {'user_id': 'x', 'name': 'هاني', 'group': 3, 'centers': 'مركز'}],
        create: (a) async => {'id': 'e', ...sent = a},
        onCreated: (e) => made = e,
      )));
      await t.pumpAndSettle();
      await t.tap(find.text('إنشاء الاختبار'));
      await t.pump();
      expect(find.text('أكمل: عنوان الاختبار'), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('exam-title')), 'النهائي');
      await t.tap(find.byKey(const ValueKey('member-x')));
      await t.pump();
      await t.tap(find.text('إنشاء الاختبار'));
      await t.pumpAndSettle();
      expect([sent!['p_circle'], sent!['p_kind'], sent!['p_items'], sent!['p_committee'], sent!['p_scheduled_at']], ['c1', 'course_final', null, ['me', 'x'], null]);
      expect(made?['id'], 'e');
      expect(t.takeException(), isNull);
    });
  });

  testWidgets('اختيار طلاب المركز: البحث لا يُضيع المختارين', (t) async {
    _phone(t, height: 1000);
    final api = _Api();
    await t.pumpWidget(_app(const SingleChildScrollView(child: CourseStudentPicker(circleId: 'c1', circleName: 'دورة')), api: api));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('pick-a')));
    await t.enterText(find.byKey(const ValueKey('picker-search')), 'بلال');
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    expect(api.queries, ['', 'بلال']);
    expect(find.text('تسجيل المختارين (1)'), findsOneWidget);
    expect(find.textContaining('أول 50'), findsOneWidget);
  });

  testWidgets('طالب من مركز آخر: طلب ضم بسبب', (t) async {
    final api = _Api();
    await t.pumpWidget(_app(const JoinRequestCard(circle: {'id': 'c1', 'name': 'دورة', 'type': 'course'}, student: {'id': 's', 'full_name': 'علي', 'center': 'مركز الهدى'}), api: api));
    await t.tap(find.text('طلب ضمه إلى «دورة»'));
    await t.pump();
    expect(api.joins, isEmpty);
    await t.enterText(find.byKey(const ValueKey('join-reason')), 'طلب ولي أمره');
    await t.tap(find.text('طلب ضمه إلى «دورة»'));
    await t.pumpAndSettle();
    expect(api.joins.single, ['c1', 's', 'طلب ولي أمره']);
    expect(find.text('أُرسل طلب الضم'), findsOneWidget);
  });

  group('طلاب الدورة (D297)', () {
    const course = {'id': 'c1', 'name': 'دورة التجويد', 'type': 'course', 'center': 'm', 'programs': <String>[]};
    const hifz = {'id': 'h1', 'name': 'حلقة الفجر', 'type': 'hifz', 'center': 'm', 'programs': ['hifz']};
    Map<String, dynamic> options(List<Map<String, dynamic>> circles) => {
          'circles': circles,
          'hifz_programs': [{'code': 'hifz', 'name': 'تحفيظ', 'measure': 'quran'}],
          'course_programs': [{'id': 'p9', 'name': 'دورة من دليل الأكاديمية'}],
        };
    Widget screen(Map<String, dynamic> o, {String? circle, _Api? api}) => ProviderScope(
          overrides: [
            apiProvider.overrideWithValue(api ?? _Api()),
            syncProvider.overrideWith(_NoSync.new),
            appStudentsProvider.overrideWith((ref) async => [
                  {'student_id': 'x', 'circle_id': 'c1', 'name': 'سالم'},
                  {'student_id': 'y', 'circle_id': 'h1', 'name': 'ماجد'},
                ]),
            finishedCoursesProvider.overrideWith((ref) async => {'c3'}),
          ],
          child: MaterialApp(home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: AddStudentBody(options: o, circleId: circle)))),
        );

    testWidgets('الدورة المحددة: مسجَّلوها وثلاث طرق، بلا قائمة دورات', (t) async {
      _phone(t, height: 1400);
      await t.pumpWidget(screen(options([course, hifz]), circle: 'c1'));
      await t.pumpAndSettle();
      expect(find.text('المسجَّلون في الدورة: 1'), findsOneWidget);
      expect(find.text('سالم'), findsOneWidget);
      expect(find.byKey(const ValueKey('pick-a')), findsOneWidget);
      await t.tap(find.text('طالب جديد'));
      await t.pumpAndSettle();
      // ولا حقل من حقول التحفيظ
      for (final f in ['البرنامج الرئيسي', 'البرنامج الفرعي', 'نظام التسميع', 'عدد الأجزاء التي يحفظها', 'خطة الشهر (صفحات)']) {
        expect(find.text('$f :'), findsNothing, reason: f);
      }
      expect(find.text('الحلقة :'), findsNothing);
      expect(find.text('اسم الطالب :'), findsOneWidget);
      await t.tap(find.text('مركز آخر'));
      await t.pumpAndSettle();
      expect(find.text('رقم هوية الطالب'), findsOneWidget);
      expect(find.byKey(const ValueKey('pick-a')), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('من له أكثر من واحدة يختار أولاً، والمنتهية لا تظهر', (t) async {
      _phone(t, height: 1400);
      await t.pumpWidget(screen(options([course, hifz, {...course, 'id': 'c3', 'name': 'دورة منتهية'}])));
      await t.pumpAndSettle();
      expect(find.text('دورة منتهية'), findsNothing);
      expect(find.text('حلقة الفجر'), findsOneWidget);
      await t.tap(find.text('دورة التجويد'));
      await t.pumpAndSettle();
      expect(find.text('المسجَّلون في الدورة: 1'), findsOneWidget);
    });

    testWidgets('التعديل: معلم الدورة لا يرى حقول التحفيظ، ومن يدرّسه التحفيظ أيضاً يراها', (t) async {
      _phone(t, height: 2200);
      Widget edit(List<Map<String, dynamic>> mine) => ProviderScope(
            overrides: [
              apiProvider.overrideWithValue(_Api()),
              formOptionsProvider.overrideWith((ref) async => options(mine)),
              appStudentProvider('s').overrideWith((ref) async => {
                    'student': {'id': 's', 'name': 'سالم', 'gender': 'm', 'username': '900'},
                    'details': {'delivery_mode': 'in_person', 'memorized_juz': 3, 'month_plan': 80},
                    'plan': {'direction': 'asc', 'start_juz': 1},
                    // مسجَّل في الاثنتين
                    'enrollments': [
                      {'id': 'e1', 'circle_id': 'c1', 'type': 'course'},
                      {'id': 'e2', 'circle_id': 'h1', 'type': 'hifz', 'program': 'hifz'},
                    ],
                  }),
            ],
            child: const MaterialApp(home: Directionality(textDirection: TextDirection.rtl, child: StudentFormScreen(studentId: 's'))),
          );
      const fields = ['البرنامج الفرعي', 'نظام التسميع', 'عدد الأجزاء التي يحفظها', 'خطة الشهر (صفحات)'];
      await t.pumpWidget(edit([course]));
      await t.pumpAndSettle();
      expect(find.text('رقم ولي الأمر :'), findsOneWidget);
      for (final f in [...fields, 'اتجاه الحفظ']) {
        expect(find.text('$f :'), findsNothing, reason: f);
      }
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(edit([course, hifz]));
      await t.pumpAndSettle();
      for (final f in fields) {
        expect(find.text('$f :'), findsOneWidget, reason: f);
      }
    });

    testWidgets('نموذج حلقة التحفيظ بحقولها، والدورة الغريبة لا تُفتح', (t) async {
      _phone(t, height: 1600);
      await t.pumpWidget(screen(options([hifz])));
      await t.pumpAndSettle();
      await t.tap(find.text('طالب جديد'));
      await t.pumpAndSettle();
      expect(find.text('البرنامج الفرعي :'), findsOneWidget);
      expect(find.text('نظام التسميع :'), findsOneWidget);
      expect(find.text('خطة الشهر (صفحات) :'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(screen(options([hifz]), circle: 'zz'));
      await t.pumpAndSettle();
      expect(find.textContaining('ليست من حلقاتك ودوراتك'), findsOneWidget);
    });

    testWidgets('حلقة التحفيظ (D300): بحث بالاسم أو الهوية، والحلقة الحالية ظاهرة، والنقل فوري', (t) async {
      _phone(t, height: 1400);
      final api = _Api();
      await t.pumpWidget(screen(options([course, hifz]), circle: 'h1', api: api));
      await t.pumpAndSettle();
      expect(find.text('المسجَّلون في الحلقة: 1'), findsOneWidget);
      expect(find.text('ماجد'), findsOneWidget);
      expect(find.text('سالم'), findsNothing); // طالب الدورة لا يختلط بطلاب الحلقة
      expect(find.text('في حلقة: حلقة العصر'), findsOneWidget);
      expect(find.text('ليس في حلقة'), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('picker-search')), 'سالم');
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(api.queries.last, 'سالم');
      await t.tap(find.byKey(const ValueKey('pick-a')));
      await t.pumpAndSettle();
      expect(find.textContaining('ينتقل إلى حلقتك فوراً بلا موافقة'), findsOneWidget);
      expect(api.enrolls, isEmpty);
      await t.tap(find.text('نقله إلى «حلقة الفجر»'));
      await t.pumpAndSettle();
      expect(api.enrolls, [['a', 'h1', 'hifz']]);
      await t.enterText(find.byKey(const ValueKey('picker-search')), '900000001');
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(find.text('زيد علي'), findsOneWidget);
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });

    testWidgets('حلقة التحفيظ (D300): طالب مركز آخر بطلب نقل وسبب', (t) async {
      _phone(t, height: 1400);
      final api = _Api();
      await t.pumpWidget(screen(options([hifz]), api: api));
      await t.pumpAndSettle();
      await t.tap(find.text('مركز آخر'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, '900000002');
      await t.tap(find.text('بحث'));
      await t.pumpAndSettle();
      expect(find.textContaining('فينتقل إلى مركزك وحلقتك'), findsOneWidget);
      await t.tap(find.text('طلب نقله إلى «حلقة الفجر»'));
      await t.pumpAndSettle();
      expect(find.text('اكتب سبب النقل'), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('join-reason')), 'انتقل سكنه');
      await t.tap(find.text('طلب نقله إلى «حلقة الفجر»'));
      await t.pumpAndSettle();
      expect(api.transfers, [['h1', 'd', 'hifz', 'انتقل سكنه']]);
      expect(api.joins, isEmpty);
    });

    testWidgets('تاريخ الالتحاق يفتح على اليوم، والميلاد على سنة أقدم (D300)', (t) async {
      _phone(t, height: 2600);
      await t.pumpWidget(screen(options([course]), circle: 'c1'));
      await t.pumpAndSettle();
      await t.tap(find.text('طالب جديد'));
      await t.pumpAndSettle();
      DateTime opened() => t.widget<DatePickerDialog>(find.byType(DatePickerDialog)).initialDate!;
      Finder field(String label) => find.descendant(of: find.ancestor(of: find.text('$label :'), matching: find.byType(Column)).first, matching: find.byType(InkWell));
      await t.tap(field('تاريخ الالتحاق بالدورة').first);
      await t.pumpAndSettle();
      expect(DateTime.now().difference(opened()).inDays, 0);
      Navigator.of(t.element(find.byType(DatePickerDialog))).pop();
      await t.pumpAndSettle();
      await t.tap(field('تاريخ الميلاد').first);
      await t.pumpAndSettle();
      expect(opened().year, 2012);
    });

    testWidgets('طلب الدورة: تاريخ الاعتماد بارز، وكل قرار بتاريخه (D300)', (t) async {
      _phone(t, height: 1400);
      await t.pumpWidget(ProviderScope(
        overrides: [
          currentUidProvider.overrideWithValue('t1'),
          courseRequestProvider('r1').overrideWith((ref) async => {
                'id': 'r1', 'name': 'دورة التجويد', 'status': 'approved', 'teacher_id': 't1', 'circle_id': 'c1', 'center': 'مركز', 'program': 'تجويد',
                'expected_students': 10, 'start_date': '2026-12-01', 'end_date': '2027-01-01', 'weekdays': [1], 'start_time': '16:00:00', 'end_time': '18:00:00',
                'gender': 'm', 'delivery_mode': 'in_person',
                'workflow': {
                  'actions': [
                    {'action': 'return', 'actor': 'هدى', 'at': '2026-12-20T09:00:00Z', 'comment': 'عدّل الوقت'},
                    {'action': 'approve', 'actor': 'سعاد', 'at': '2026-12-22T09:00:00Z', 'comment': null},
                  ],
                },
              }),
        ],
        child: const MaterialApp(home: Directionality(textDirection: TextDirection.rtl, child: CourseRequestScreen(id: 'r1'))),
      ));
      await t.pumpAndSettle();
      expect(find.text('تاريخ الاعتماد :'), findsOneWidget);
      expect(find.textContaining('22 ديسمبر 2026'), findsNWidgets(2));
      expect(find.textContaining('20 ديسمبر 2026'), findsOneWidget);
      expect(find.text('الملاحظة: عدّل الوقت'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });
}
