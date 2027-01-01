// جلسة تعبر منتصف الليل: تنبيه الليلة، ويوم الرصد في شاشة الطالب. ورسالة التكرار: زر التعديل، ومسح الرسالة والنموذج بعده.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sufaraa_app/core/errors.dart';
import 'package:sufaraa_app/core/offline_actions.dart';
import 'package:sufaraa_app/core/providers.dart';
import 'package:sufaraa_app/core/quran.dart';
import 'package:sufaraa_app/core/sync.dart';
import 'package:sufaraa_app/core/work_void.dart';
import 'package:sufaraa_app/data/api.dart';
import 'package:sufaraa_app/data/local_views.dart';
import 'package:sufaraa_app/features/today/work_screen.dart';
import 'package:sufaraa_app/widgets/night_session.dart';

class _Api extends Fake implements TeacherApi {
  @override
  Future<Map<String, dynamic>> studentWork(String studentId, {String? cursor, int limit = 30, String? program}) async => {'items': []};
}

class _Sync extends SyncController {
  @override
  SyncState build() => const SyncState(queued: 0);
  @override
  Future<void> syncNow({bool force = false, bool quiet = false}) async {}
}

class _Actions extends Fake implements OfflineActions {
  _Actions(this.edits);
  final List<WorkEdit> edits;
  @override
  Future<bool> updateWork(Map<String, dynamic> w, WorkEdit e, String circleId, String date) async {
    edits.add(e);
    return true;
  }
}

final _day = {
  'circle': {'id': 'c1', 'name': 'الخامس', 'type': 'hifz'},
  'date': '2026-12-30',
  'students': [
    {
      'student_id': 's1', 'name': 'يوسف شراب', 'program': 'arabic_reading',
      'program_info': {'measure': 'book', 'book_pages': 42, 'name': 'قراءة عربية'},
      'attendance': {'status': 'present'}, 'open_assignments': [],
      'work': [{'id': 'w1', 'student_id': 's1', 'kind': 'reading', 'quarters': 168, 'start_idx': 1, 'end_idx': 42, 'version': 1, 'work_date': '2026-12-30', 'program': 'arabic_reading', 'note': 'ممتاز رائع'}],
    },
  ],
};

void main() {
  setUpAll(() async {
    await Quran.load();
    await ErrorDictionary.load();
  });

  Future<void> pump(WidgetTester t, Widget child, {List<WorkEdit>? edits, DateTime? now}) async {
    t.view.physicalSize = const Size(860, 4000);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [
        apiProvider.overrideWithValue(_Api()),
        currentUidProvider.overrideWithValue('t1'),
        clockProvider.overrideWithValue(() => now ?? DateTime(2026, 12, 31, 0, 4)),
        localViewsProvider.overrideWith((ref) async => LocalViews({'generated_at': '2026-12-30T21:00:00Z', 'circles': []}, [])),
        circleDayProvider('c1').overrideWith((ref) async => _day),
        selectedYmdProvider.overrideWithValue('2026-12-30'),
        offlineActionsProvider.overrideWithValue(_Actions(edits ?? [])),
        syncProvider.overrideWith(_Sync.new),
      ],
      child: MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
        home: child,
      ),
    ));
    await t.pumpAndSettle();
  }

  // محاولة حفظ قراءة ثانية: 1 إلى 34 «جيد»
  Future<void> duplicate(WidgetTester t) async {
    await t.enterText(find.widgetWithText(TextField, 'من صفحة'), '1');
    await t.enterText(find.widgetWithText(TextField, 'إلى صفحة'), '34');
    await t.tap(find.text('حفظ فقط'));
    await t.pumpAndSettle();
    expect(find.textContaining('سُجّل هذا النوع'), findsOneWidget);
  }

  testWidgets('يوم الرصد ظاهر في شاشة الطالب', (t) async {
    await pump(t, const WorkScreen(circleId: 'c1', studentId: 's1'));
    expect(find.text('يوم الرصد: الأربعاء، 30 ديسمبر'), findsOneWidget);
  });

  testWidgets('رسالة التكرار معها زر يفتح السجل القائم', (t) async {
    await pump(t, const WorkScreen(circleId: 'c1', studentId: 's1'));
    expect(find.text('تعديل السجل القائم'), findsNothing);
    await duplicate(t);
    await t.tap(find.text('تعديل السجل القائم'));
    await t.pumpAndSettle();
    expect(find.text('تعديل العمل المرصود'), findsOneWidget);
    expect(find.widgetWithText(TextField, '42'), findsOneWidget);
  });

  testWidgets('بعد نجاح التعديل تختفي الرسالة ويفرغ النموذج', (t) async {
    final edits = <WorkEdit>[];
    await pump(t, const WorkScreen(circleId: 'c1', studentId: 's1'), edits: edits);
    await duplicate(t);
    await t.tap(find.byTooltip('تعديل العمل'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, '42'), '34');
    await t.tap(find.text('حفظ التعديل'));
    await t.pumpAndSettle();
    expect(edits.single.end, 34);
    expect(find.textContaining('سُجّل هذا النوع'), findsNothing);
    expect(find.widgetWithText(TextField, '34'), findsNothing);
  });

  testWidgets('التراجع عن التعديل يُبقي الرسالة وما كُتب', (t) async {
    await pump(t, const WorkScreen(circleId: 'c1', studentId: 's1'));
    await duplicate(t);
    await t.tap(find.text('تعديل السجل القائم'));
    await t.pumpAndSettle();
    await t.tap(find.text('تراجع'));
    await t.pumpAndSettle();
    expect(find.textContaining('سُجّل هذا النوع'), findsOneWidget);
    expect(find.widgetWithText(TextField, '34'), findsOneWidget);
  });

  testWidgets('تنبيه الليلة: يكمل أمس افتراضياً، وزر يبدأ اليوم الجديد', (t) async {
    await pump(t, const Scaffold(body: NightSessionCard(day: {'date': '2026-12-30', 'today': '2026-12-31', 'night_remaining': 7})));
    expect(find.text('تُكمل رصد الأربعاء، 30 ديسمبر'), findsOneWidget);
    expect(find.textContaining('بقي 7 طلاب'), findsOneWidget);
    final c = ProviderScope.containerOf(t.element(find.byType(NightSessionCard)));
    await t.tap(find.text('ابدأ الخميس، 31 ديسمبر'));
    await t.pumpAndSettle();
    expect(c.read(recordingDayProvider), '2026-12-31');
  });

  testWidgets('لا تنبيه في يوم عادي', (t) async {
    await pump(t, const Scaffold(body: NightSessionCard(day: {'date': '2026-12-31', 'today': '2026-12-31', 'night_remaining': null})));
    expect(find.textContaining('تُكمل رصد'), findsNothing);
  });
}
