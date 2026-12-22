// D277 (spec/114 §4): قفل التطبيق حتى يؤكد المعلم بياناته، وشاشة «بياناتي» بقواعد الموقع نفسها
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sufaraa_app/core/errors.dart';
import 'package:sufaraa_app/core/profile_gate.dart';
import 'package:sufaraa_app/core/providers.dart';
import 'package:sufaraa_app/core/sync.dart';
import 'package:sufaraa_app/core/teacher_profile.dart';
import 'package:sufaraa_app/data/api.dart';
import 'package:sufaraa_app/features/profile/my_profile_screen.dart';
import 'package:sufaraa_app/theme/theme.dart';

class _Api implements TeacherApi {
  Map<String, dynamic>? saved;
  Object? fail;
  Object? loadFail;
  @override
  Future<Map<String, dynamic>> myProfile() async {
    if (loadFail != null) throw loadFail!;
    return {
      'profile': {'full_name': 'إسلام عمر', 'phone': '+970599123456', 'birth_date': '1990-05-01'},
      'details': {
        'whatsapp': null, 'national_id': '******123', 'marital_status': 'married', 'quran_memorized_parts': 30,
        'tajweed_courses': [{'courseName': 'تأهيلية', 'issuer': 'دار القرآن'}, {'courseName': 'عليا', 'issuer': null}],
      },
      'cv': {'name': 'سيرتي.pdf'},
    };
  }

  @override
  Future<Object?> saveMyProfile(Map<String, dynamic> args) async {
    if (fail != null) throw fail!;
    return saved = args;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Sync extends SyncController {
  static int runs = 0;
  @override
  SyncState build() => const SyncState();
  @override
  Future<void> syncNow({bool force = false, bool quiet = false}) async => runs++;
}

({Map<String, String> errors, Map<String, dynamic> args}) run(Map<String, String> v) => checkTeacherProfile(v, fullQuranMastered: false, today: '2026-12-22');
const good = {'full_name': 'أحمد محمد', 'phone': '0599123456', 'whatsapp': '00970599123456'};

void main() {
  group('القفل', () {
    test('العلم في جذر me() كما يعيده الخادم', () {
      expect(teacherProfilePending({'teacher_profile_pending': true}), isTrue);
      expect(teacherProfilePending({'teacher_profile_pending': false}), isFalse);
      expect(teacherProfilePending({'profile': {}}), isFalse, reason: 'خادم أقدم لا يقفل أحداً');
    });
    test('المقفل يُوجَّه من كل شاشة إلى الإكمال، والمزامنة متاحة له، وغيره لا يتأثر', () {
      String? go(String at, {String? uid = 'a', String? pending = 'a'}) => profileGateRedirect(uid: uid, pendingFor: pending, location: at);
      for (final at in ['/home', '/circle/:id', '/my-profile', '/account']) {
        expect(go(at), '/complete-profile', reason: at);
      }
      expect(go('/complete-profile'), isNull);
      expect(go('/sync'), isNull);
      expect(go('/home', uid: 'b'), isNull, reason: 'حساب آخر على الجهاز نفسه');
      expect(go('/complete-profile', pending: null), '/home');
    });
    test('القفل يبقى بعد إعادة الفتح دون اتصال، ويُرفع بحفظ صاحبه وحده', () async {
      SharedPreferences.setMockInitialValues({});
      await setProfilePending('a', true);
      profilePendingFor.value = null;
      await loadProfileGate();
      expect(profilePendingFor.value, 'a');
      await setProfilePending('b', false);
      expect(profilePendingFor.value, 'a');
      await setProfilePending('a', false);
      await loadProfileGate();
      expect(profilePendingFor.value, isNull);
    });
  });

  group('الفحص (حالات teacher-profile.test.ts)', () {
    test('الحد الأدنى صالح، والباقي اختياري', () {
      final r = run(good);
      expect(r.errors, isEmpty);
      expect(r.args['p_phone'], '+970599123456');
      expect(r.args['p_whatsapp'], '+970599123456');
      expect(r.args['p_birth_date'], isNull);
      expect(r.args['p_quran_memorized_parts'], isNull);
    });
    test('كل الأخطاء دفعة واحدة', () {
      expect(run({'birth_date': '2030-01-01', 'quran_memorized_parts': '31'}).errors.keys.toSet(), {'full_name', 'phone', 'whatsapp', 'birth_date', 'quran_memorized_parts'});
    });
    test('سبب رفض الرقم محدد', () {
      expect(phoneProblem('059912345', 'رقم الواتساب'), contains('ناقص: كتبت 9'));
      expect(phoneProblem('05991234567', 'رقم الواتساب'), contains('زائد: كتبت 11'));
      expect(phoneProblem('0599 abc', 'رقم الواتساب'), contains('حروف'));
      expect(phoneProblem('0791234567', 'رقم الواتساب'), contains('رمز الدولة'));
      expect(phoneProblem('٠٥٩٩١٢٣٤٥٦', 'رقم الواتساب'), isNull);
      expect(savedPhonePreview('01012345678'), '00201012345678');
    });
    test('الأجزاء بالأرقام العربية، والدورات سطراً سطراً', () {
      final a = run({...good, 'quran_memorized_parts': '٣٠', 'tajweed_courses': 'تجويد | دار القرآن\n\nأحكام'}).args;
      expect(a['p_quran_memorized_parts'], 30);
      expect(a['p_tajweed_courses'], [{'courseName': 'تجويد', 'issuer': 'دار القرآن'}, {'courseName': 'أحكام', 'issuer': null}]);
    });
    test('السيرة الذاتية: النوع والحجم', () {
      expect(cvProblem('a.exe', 10), contains('نوع الملف'));
      expect(cvProblem('a.pdf', 0), contains('فارغ'));
      expect(cvProblem('a.PDF', 6 * 1024 * 1024), contains('6.0'));
      expect(cvProblem('سيرتي.docx', 1000), isNull);
    });
    test('نصوص الأخطاء مطابقة للموقع', () {
      final web = File('../web/lib/teacher-profile.ts').readAsStringSync() + File('../web/lib/cv-file.ts').readAsStringSync();
      final app = File('lib/core/teacher_profile.dart').readAsStringSync();
      String ar(String s) => s.replaceAll(RegExp(r'\$\{[^}]*\}|\$\w+'), '§');
      for (final part in ['اكتب اسمك كما تريده في التقارير والشهادات', 'فيه حروف أو رموز. اكتب الأرقام فقط', 'يتكون من 10 أرقام', 'يتكون من 11 رقماً', 'إن كان من خارج فلسطين ومصر', 'صحّح السنة', 'بأربعة أرقام، مثل 1990', 'اكتب عدداً صحيحاً من 0 إلى 30', 'اختصره', 'بصيغة PDF أو Word أو صورة', 'صغّره أو احفظه بصيغة PDF']) {
        expect(ar(web), contains(part));
        expect(ar(app), contains(part));
      }
    });
  });

  group('الشاشة', () {
    late _Api api;
    setUp(() {
      api = _Api();
      _Sync.runs = 0;
      SharedPreferences.setMockInitialValues({});
      profilePendingFor.value = 'u1';
    });
    Future<void> pump(WidgetTester t, {double height = 2400}) async {
      t.view.physicalSize = Size(390, height);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(ProviderScope(
        overrides: [
          apiProvider.overrideWithValue(api),
          currentUidProvider.overrideWithValue('u1'),
          meProvider.overrideWith((ref) async => {'profile': {'id': 'u1'}}),
          syncProvider.overrideWith(_Sync.new),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(),
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
          home: const MyProfileScreen(gate: true),
        ),
      ));
      await t.pumpAndSettle();
    }

    Future<void> save(WidgetTester t) async {
      await t.ensureVisible(find.text('حفظ وفتح التطبيق'));
      await t.tap(find.text('حفظ وفتح التطبيق'));
      await t.pumpAndSettle();
    }

    testWidgets('بلا واتساب: لا يُرسل شيء، والسبب تحت الحقل وفي الملخص، والقفل باقٍ', (t) async {
      await pump(t);
      expect(_Sync.runs, 1, reason: 'ما سُجّل قبل القفل يُرسل');
      expect(find.text('سيرتي.pdf'), findsOneWidget);
      expect(find.text('تأهيلية | دار القرآن\nعليا'), findsOneWidget);
      await save(t);
      expect(api.saved, isNull);
      expect(find.textContaining('رقم الواتساب مطلوب. اكتبه'), findsNWidgets(2));
      expect(profilePendingFor.value, 'u1');
    });

    testWidgets('«هو رقم الجوال نفسه» ثم الحفظ: يُرسل كل شيء ويُرفع القفل', (t) async {
      await pump(t);
      await t.tap(find.text('هو رقم الجوال نفسه'));
      await save(t);
      expect(api.saved!['p_whatsapp'], '+970599123456');
      expect(api.saved!['p_marital_status'], 'married');
      expect(api.saved!['p_birth_date'], '1990-05-01');
      expect(api.saved!['p_tajweed_courses'], hasLength(2));
      expect(jsonEncode(api.saved), isNot(contains('national_id')));
      expect(profilePendingFor.value, isNull);
    });

    testWidgets('رفض الخادم أو انقطاعه: رسالة محددة، وما كُتب باقٍ', (t) async {
      api.fail = ApiError('network');
      await pump(t);
      await t.enterText(find.byKey(const ValueKey('tp-whatsapp')), '0567654321');
      await save(t);
      expect(find.textContaining('لم يصل رد من الخادم'), findsOneWidget);
      expect(find.text('0567654321'), findsOneWidget);
      expect(profilePendingFor.value, 'u1');
      api.fail = ApiError('conflict', text: 'رقم الجوال هذا مسجل لحساب آخر');
      await save(t);
      expect(find.text('رقم الجوال هذا مسجل لحساب آخر'), findsOneWidget);
    });

    testWidgets('تعذّر التحميل: لا نموذج فارغ، بل السبب وإعادة المحاولة والخروج', (t) async {
      api.loadFail = ApiError('network');
      await pump(t, height: 800);
      expect(find.text('حفظ وفتح التطبيق'), findsNothing);
      expect(find.text('إعادة المحاولة'), findsOneWidget);
      expect(find.text('تسجيل الخروج'), findsOneWidget);
      expect(find.textContaining('يحتاج اتصالاً بالإنترنت مرة واحدة'), findsOneWidget);
    });
  });
}
